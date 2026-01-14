// lib/driver/driver_onboarding_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverOnboardingScreen extends StatefulWidget {
  const DriverOnboardingScreen({super.key});

  @override
  State<DriverOnboardingScreen> createState() => _DriverOnboardingScreenState();
}

class _DriverOnboardingScreenState extends State<DriverOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  int _step = 0;
  bool _saving = false;
  String? _error;

  // --- Basic ---
  final _fullNameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  // --- Identity (license / national ID etc) ---
  final _idTypeCtrl = TextEditingController(text: 'Driver License');
  final _idNumberCtrl = TextEditingController();
  final _idExpiryCtrl = TextEditingController(); // keep as text for now

  // --- Vehicle ---
  final _vehicleMakeCtrl = TextEditingController();
  final _vehicleModelCtrl = TextEditingController();
  final _vehicleColorCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();

  // --- Papers (placeholders for now; uploads pinned) ---
  final _licenseDocRefCtrl = TextEditingController(); // e.g. "will_upload"
  final _carPapersRefCtrl = TextEditingController(); // e.g. "will_upload"
  final _profilePhotoRefCtrl = TextEditingController(text: 'will_upload');

  // --- Services ---
  final Set<String> _serviceTypes = {'car'};
  final _services = const [
    {'key': 'car', 'label': 'Car'},
    {'key': 'bike', 'label': 'Bike'},
    {'key': 'tuktuk', 'label': 'TukTuk'},
    {'key': 'xl', 'label': 'XL'},
    {'key': 'delivery', 'label': 'Delivery'},
  ];

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _phoneCtrl.dispose();
    _idTypeCtrl.dispose();
    _idNumberCtrl.dispose();
    _idExpiryCtrl.dispose();
    _vehicleMakeCtrl.dispose();
    _vehicleModelCtrl.dispose();
    _vehicleColorCtrl.dispose();
    _plateCtrl.dispose();
    _licenseDocRefCtrl.dispose();
    _carPapersRefCtrl.dispose();
    _profilePhotoRefCtrl.dispose();
    super.dispose();
  }

  Future<void> _ensureDriverProfileDoc() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Not signed in');

    final profileRef = FirebaseFirestore.instance
        .collection('driverProfiles')
        .doc(user.uid);

    final snap = await profileRef.get();
    if (!snap.exists) {
      await profileRef.set({
        'uid': user.uid,
        'onboardingCompleted': false,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  }

  Future<void> _saveStepData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Not signed in');

    final profileRef = FirebaseFirestore.instance
        .collection('driverProfiles')
        .doc(user.uid);

    await profileRef.set({
      'uid': user.uid,
      'fullName': _fullNameCtrl.text.trim(),
      'phone': _phoneCtrl.text.trim(),
      'identity': {
        'type': _idTypeCtrl.text.trim(),
        'number': _idNumberCtrl.text.trim(),
        'expiry': _idExpiryCtrl.text.trim(),
        'docRef': _licenseDocRefCtrl.text.trim(),
      },
      'vehicle': {
        'make': _vehicleMakeCtrl.text.trim(),
        'model': _vehicleModelCtrl.text.trim(),
        'color': _vehicleColorCtrl.text.trim(),
        'plate': _plateCtrl.text.trim(),
        'papersRef': _carPapersRefCtrl.text.trim(),
      },
      'profilePhotoRef': _profilePhotoRefCtrl.text.trim(),
      'serviceTypes': _serviceTypes.toList(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// ✅ FINISH: mark onboarding complete AND create driverLocations/{uid}
  Future<void> _finishOnboarding() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Not signed in');

    final fs = FirebaseFirestore.instance;
    final profileRef = fs.collection('driverProfiles').doc(user.uid);
    final driverLocRef = fs.collection('driverLocations').doc(user.uid);

    // Default simulated location (Banjul-ish) – tweak later
    const defaultLat = 13.4531;
    const defaultLng = -16.5775;

    final batch = fs.batch();

    batch.set(profileRef, {
      'onboardingCompleted': true,
      'completedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    batch.set(driverLocRef, {
      'driverId': user.uid,
      'isOnline': false,
      'isBusy': false,
      'activeRideId': null,
      'serviceTypes': _serviceTypes.toList(),
      'location': {'lat': defaultLat, 'lng': defaultLng},
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  void _next() async {
    setState(() => _error = null);

    // Validate per-step
    if (_step == 0) {
      if (_fullNameCtrl.text.trim().isEmpty) {
        setState(() => _error = 'Full name is required.');
        return;
      }
    }
    if (_step == 1) {
      if (_idNumberCtrl.text.trim().isEmpty) {
        setState(() => _error = 'ID / License number is required.');
        return;
      }
    }
    if (_step == 2) {
      if (_plateCtrl.text.trim().isEmpty) {
        setState(() => _error = 'Vehicle plate is required.');
        return;
      }
    }
    if (_step == 3) {
      if (_serviceTypes.isEmpty) {
        setState(() => _error = 'Select at least one service type.');
        return;
      }
    }

    setState(() => _saving = true);
    try {
      await _ensureDriverProfileDoc();
      await _saveStepData();

      if (_step < 3) {
        setState(() => _step += 1);
      } else {
        await _finishOnboarding();
        if (!mounted) return;
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(true); // return success
        }
      }
    } catch (e) {
      setState(() => _error = 'Failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _back() {
    if (_step == 0) return;
    setState(() => _step -= 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        title: const Text(
          'Driver setup',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        centerTitle: false,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              _ProgressHeader(step: _step),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.03),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ListView(
                    children: [
                      if (_error != null) ...[
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Form(key: _formKey, child: _buildStep()),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _saving ? null : _back,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _brandCharcoal,
                                side: BorderSide(color: Colors.grey.shade300),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                              ),
                              child: const Text('Back'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: _saving ? null : _next,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _brandPink,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                              ),
                              child:
                                  _saving
                                      ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          valueColor: AlwaysStoppedAnimation(
                                            Colors.white,
                                          ),
                                        ),
                                      )
                                      : Text(_step < 3 ? 'Continue' : 'Finish'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStep() {
    switch (_step) {
      case 0:
        return _StepSection(
          title: 'Personal details',
          children: [
            _field(_fullNameCtrl, 'Full name', 'e.g. Lamin Jallow'),
            const SizedBox(height: 10),
            _field(_phoneCtrl, 'Phone (optional)', 'e.g. +220 3xx xxxx'),
            const SizedBox(height: 12),
            _helper(
              'Note: photo upload is pinned for now. We’ll store a placeholder reference.',
            ),
            const SizedBox(height: 10),
            _field(
              _profilePhotoRefCtrl,
              'Profile photo ref (placeholder)',
              'e.g. will_upload',
            ),
          ],
        );

      case 1:
        return _StepSection(
          title: 'Identity verification',
          children: [
            _field(_idTypeCtrl, 'ID type', 'e.g. Driver License'),
            const SizedBox(height: 10),
            _field(_idNumberCtrl, 'ID / License number', 'e.g. DL-123456'),
            const SizedBox(height: 10),
            _field(_idExpiryCtrl, 'Expiry date (optional)', 'e.g. 2028-12-31'),
            const SizedBox(height: 10),
            _field(
              _licenseDocRefCtrl,
              'License doc ref (placeholder)',
              'e.g. will_upload',
            ),
          ],
        );

      case 2:
        return _StepSection(
          title: 'Vehicle details',
          children: [
            _field(_vehicleMakeCtrl, 'Make', 'e.g. Toyota'),
            const SizedBox(height: 10),
            _field(_vehicleModelCtrl, 'Model', 'e.g. Corolla'),
            const SizedBox(height: 10),
            _field(_vehicleColorCtrl, 'Color', 'e.g. White'),
            const SizedBox(height: 10),
            _field(_plateCtrl, 'Plate number', 'e.g. BJL 1234 A'),
            const SizedBox(height: 10),
            _field(
              _carPapersRefCtrl,
              'Car papers ref (placeholder)',
              'e.g. will_upload',
            ),
          ],
        );

      default:
        return _StepSection(
          title: 'Services you offer',
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children:
                  _services.map((s) {
                    final key = s['key']!;
                    final label = s['label']!;
                    final selected = _serviceTypes.contains(key);
                    return ChoiceChip(
                      label: Text(label),
                      selected: selected,
                      selectedColor: _brandPink,
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : _brandCharcoal,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _serviceTypes.add(key);
                          } else {
                            if (_serviceTypes.length == 1) return;
                            _serviceTypes.remove(key);
                          }
                        });
                      },
                    );
                  }).toList(),
            ),
            const SizedBox(height: 12),
            _helper(
              'You can change these later in the driver screen. For now, pick what you want to receive.',
            ),
          ],
        );
    }
  }

  Widget _field(TextEditingController c, String label, String hint) {
    return TextField(
      controller: c,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: const Color(0xFFF4F4F6),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _helper(String text) {
    return Text(
      text,
      style: TextStyle(fontSize: 12, color: Colors.grey.shade700, height: 1.3),
    );
  }
}

class _ProgressHeader extends StatelessWidget {
  final int step;
  const _ProgressHeader({required this.step});

  @override
  Widget build(BuildContext context) {
    const total = 4;
    return Row(
      children: List.generate(total, (i) {
        final active = i <= step;
        return Expanded(
          child: Container(
            height: 6,
            margin: EdgeInsets.only(right: i == total - 1 ? 0 : 6),
            decoration: BoxDecoration(
              color: active ? _brandPink : Colors.grey.shade300,
              borderRadius: BorderRadius.circular(100),
            ),
          ),
        );
      }),
    );
  }
}

class _StepSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _StepSection({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: _brandCharcoal,
          ),
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    );
  }
}
