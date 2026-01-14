import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class RoleSelectionScreen extends StatefulWidget {
  const RoleSelectionScreen({super.key});

  @override
  State<RoleSelectionScreen> createState() => _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends State<RoleSelectionScreen> {
  bool _saving = false;
  String? _error;

  Future<void> _setRole(String chosenRole) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final fs = FirebaseFirestore.instance;
      final userRef = fs.collection('users').doc(user.uid);

      final roles =
          chosenRole == 'driver'
              ? <String>['rider', 'driver']
              : <String>['rider'];

      await fs.runTransaction((tx) async {
        final snap = await tx.get(userRef);
        final now = FieldValue.serverTimestamp();

        tx.set(userRef, {
          'uid': user.uid,
          'email': user.email,
          'roles': roles,
          'activeRole': chosenRole,
          'role': FieldValue.delete(), // delete legacy single-role field
          if (!snap.exists) 'createdAt': now,
          'updatedAt': now,
        }, SetOptions(merge: true));
      });

      final riderRef = fs.collection('riderProfiles').doc(user.uid);
      final riderSnap = await riderRef.get();
      await riderRef.set({
        'uid': user.uid,
        'displayName': user.email?.split('@').first ?? 'Rider',
        'photoUrl': null,
        'ratingAvg': 0.0,
        'ratingCount': 0,
        if (!riderSnap.exists) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (chosenRole == 'driver') {
        final driverRef = fs.collection('driverProfiles').doc(user.uid);
        final snap = await driverRef.get();
        if (!snap.exists) {
          await driverRef.set({
            'uid': user.uid,
            'onboardingCompleted': false,
            'serviceTypes': ['car'],
            'ratingAvg': 0.0,
            'ratingCount': 0,
            'updatedAt': FieldValue.serverTimestamp(),
            'createdAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        elevation: 0,
        title: const Text('Choose role'),
      ),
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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Continue as…',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: _brandCharcoal,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Your choice is saved and routing is automatic.',
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 16),

                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: _saving ? null : () => _setRole('rider'),
                        icon: const Icon(Icons.person_pin_circle_outlined),
                        label: const Text('Rider'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brandPink,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: _saving ? null : () => _setRole('driver'),
                        icon: const Icon(Icons.directions_car_filled),
                        label: const Text('Driver'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _brandCharcoal,
                          side: const BorderSide(color: _brandCharcoal),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),

                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: const TextStyle(color: Colors.red, fontSize: 12),
                      ),
                    ],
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
