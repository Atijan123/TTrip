import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class ModeSelectorScreen extends StatelessWidget {
  const ModeSelectorScreen({super.key});

  Future<void> _signOut(BuildContext context) async {
    await FirebaseAuth.instance.signOut();
  }

  Future<void> _setActiveRole(BuildContext context, String role) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final fs = FirebaseFirestore.instance;
    final userRef = fs.collection('users').doc(user.uid);

    try {
      // 1) Set activeRole (and keep uid/email updated)
      await userRef.set({
        'uid': user.uid,
        'email': user.email,
        'activeRole': role,
        'updatedAt': FieldValue.serverTimestamp(),
        // If the legacy "role" field exists, remove it so it can't override anything later.
        'role': FieldValue.delete(),
      }, SetOptions(merge: true));

      // 2) Ensure roles contains rider/driver without overwriting the list.
      if (role == 'driver') {
        await userRef.set({
          'roles': FieldValue.arrayUnion(['driver', 'rider']),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        // 3) Create driver profile ONLY if it doesn't exist (do not reset onboarding)
        final driverRef = fs.collection('driverProfiles').doc(user.uid);
        final snap = await driverRef.get();
        if (!snap.exists) {
          await driverRef.set({
            'uid': user.uid,
            'onboardingCompleted': false,
            'serviceTypes': ['car'],
            'ratingAvg': 0.0,
            'ratingCount': 0,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      } else {
        await userRef.set({
          'roles': FieldValue.arrayUnion(['rider']),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      // No pop. AuthGate sees activeRole change and routes.
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error switching mode: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.local_taxi, color: _brandPink),
                        const SizedBox(width: 8),
                        Text(
                          'Choose mode',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: _brandCharcoal,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Sign out',
                          onPressed: () => _signOut(context),
                          icon: const Icon(Icons.logout, color: _brandCharcoal),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'One app, two roles. Your choice is saved.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.person_pin_circle_outlined),
                        label: const Text('Continue as Rider'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brandPink,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => _setActiveRole(context, 'rider'),
                      ),
                    ),
                    const SizedBox(height: 10),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.directions_car_filled),
                        label: const Text('Continue as Driver'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _brandCharcoal,
                          side: const BorderSide(color: _brandCharcoal),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => _setActiveRole(context, 'driver'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
