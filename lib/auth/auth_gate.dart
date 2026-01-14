import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:rider_app/role_selection_screen.dart';
import 'package:rider_app/mode_selector_screen.dart';
import 'package:rider_app/home_screen.dart'; // RiderHomeScreen
import 'package:rider_app/driver/driver_home_screen.dart';
import 'package:rider_app/driver/driver_onboarding_screen.dart';

import 'sign_in_screen.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnap) {
        if (authSnap.connectionState == ConnectionState.waiting) {
          return const _SplashLoading();
        }

        final user = authSnap.data;
        if (user == null) return const SignInScreen();

        return _RoleRouter(user: user);
      },
    );
  }
}

class _RoleRouter extends StatefulWidget {
  final User user;
  const _RoleRouter({required this.user});

  @override
  State<_RoleRouter> createState() => _RoleRouterState();
}

class _RoleRouterState extends State<_RoleRouter> {
  bool _bootstrapped = false;
  String? _bootstrapError;

  Future<void> _ensureUserDoc() async {
    try {
      final fs = FirebaseFirestore.instance;
      final userRef = fs.collection('users').doc(widget.user.uid);
      final snap = await userRef.get();

      if (!snap.exists) {
        await userRef.set({
          'uid': widget.user.uid,
          'email': widget.user.email,
          'roles': <String>[],
          'activeRole': null,
          'role': FieldValue.delete(), // remove legacy
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        await userRef.set({
          'email': widget.user.email,
          'role': FieldValue.delete(), // remove legacy
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      _bootstrapError = e.toString();
    } finally {
      if (mounted) setState(() => _bootstrapped = true);
    }
  }

  @override
  void initState() {
    super.initState();
    _ensureUserDoc();
  }

  @override
  Widget build(BuildContext context) {
    if (!_bootstrapped) return const _SplashLoading();
    if (_bootstrapError != null) return _ErrorScreen(message: _bootstrapError!);

    final userDocStream = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.user.uid)
        .snapshots();

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: userDocStream,
      builder: (context, userSnap) {
        if (userSnap.hasError) {
          return _ErrorScreen(message: userSnap.error.toString());
        }
        if (!userSnap.hasData) return const _SplashLoading();

        final data = userSnap.data!.data();
        if (data == null) return const RoleSelectionScreen();

        final roles = (data['roles'] as List?)?.cast<String>() ?? <String>[];
        final activeRole = (data['activeRole'] as String?)?.trim();

        if (roles.isEmpty) return const RoleSelectionScreen();

        final hasRider = roles.contains('rider');
        final hasDriver = roles.contains('driver');

        if (hasRider &&
            hasDriver &&
            (activeRole == null || activeRole.isEmpty)) {
          return const ModeSelectorScreen();
        }

        final roleToUse =
            (activeRole != null && activeRole.isNotEmpty && roles.contains(activeRole))
                ? activeRole
                : roles.first;

        if (roleToUse == 'rider') {
          return const RiderHomeScreen();
        }

        if (roleToUse == 'driver') {
          final driverProfileStream = FirebaseFirestore.instance
              .collection('driverProfiles')
              .doc(widget.user.uid)
              .snapshots();

          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: driverProfileStream,
            builder: (context, dsnap) {
              if (dsnap.hasError) {
                return _ErrorScreen(message: dsnap.error.toString());
              }
              if (!dsnap.hasData) return const _SplashLoading();

              final pdata = dsnap.data!.data();
              final completed =
                  (pdata?['onboardingCompleted'] as bool?) ?? false;

              return completed
                  ? const DriverHomeScreen()
                  : const DriverOnboardingScreen();
            },
          );
        }

        return const RoleSelectionScreen();
      },
    );
  }
}

class _SplashLoading extends StatelessWidget {
  const _SplashLoading();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFFF6F6F8),
      body: Center(child: CircularProgressIndicator()),
    );
  }
}

class _ErrorScreen extends StatelessWidget {
  final String message;
  const _ErrorScreen({required this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(message, style: const TextStyle(color: Colors.red)),
        ),
      ),
    );
  }
}
