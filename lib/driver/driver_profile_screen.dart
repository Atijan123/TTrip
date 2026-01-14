import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverProfileScreen extends StatefulWidget {
  const DriverProfileScreen({super.key});

  @override
  State<DriverProfileScreen> createState() => _DriverProfileScreenState();
}

class _DriverProfileScreenState extends State<DriverProfileScreen> {
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;
  final _storage = FirebaseStorage.instance;

  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _vehicleColorCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();

  String _vehicleType = 'car';
  String? _photoUrl;

  bool _loading = true;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _error;
  double? _photoProgress; // 0..1

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _vehicleColorCtrl.dispose();
    _plateCtrl.dispose();
    super.dispose();
  }

  String get _uid => _auth.currentUser!.uid;

  DocumentReference<Map<String, dynamic>> get _profileRef =>
      _db.collection('driverProfiles').doc(_uid);

  Future<void> _load() async {
    final user = _auth.currentUser;
    if (user == null) {
      setState(() {
        _loading = false;
        _error = 'Not signed in.';
      });
      return;
    }

    try {
      final snap = await _profileRef.get();
      if (snap.exists) {
        final d = snap.data()!;
        _nameCtrl.text = (d['displayName'] ?? '') as String;
        _phoneCtrl.text = (d['phone'] ?? '') as String;
        _photoUrl = d['photoUrl'] as String?;
        _vehicleType = (d['vehicleType'] ?? 'car') as String;
        _vehicleColorCtrl.text = (d['vehicleColor'] ?? '') as String;
        _plateCtrl.text = (d['plateNumber'] ?? '') as String;
      } else {
        // Create starter doc
        await _profileRef.set({
          'displayName': '',
          'phone': '',
          'photoUrl': null,
          'vehicleType': 'car',
          'vehicleColor': '',
          'plateNumber': '',
          'profileComplete': false,
          'docs': {
            'licenseUrl': null,
            'registrationUrl': null,
            'insuranceUrl': null,
          },
          'docsComplete': false,
          'verificationStatus': 'draft',
          'isVerified': false,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      setState(() => _error = 'Failed to load profile: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _computeProfileComplete({
    required String name,
    required String phone,
    required String vehicleType,
    required String vehicleColor,
    required String plate,
    required String? photoUrl,
  }) {
    return name.trim().isNotEmpty &&
        phone.trim().isNotEmpty &&
        vehicleType.trim().isNotEmpty &&
        vehicleColor.trim().isNotEmpty &&
        plate.trim().isNotEmpty &&
        (photoUrl != null && photoUrl.trim().isNotEmpty);
  }

  Future<void> _pickAndUploadPhoto() async {
    setState(() {
      _error = null;
      _uploadingPhoto = true;
    });

    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
        allowMultiple: false,
      );

      if (res == null || res.files.isEmpty) return;

      final file = res.files.single;
      final bytes = file.bytes;
      if (bytes == null) {
        throw Exception('Could not read selected file bytes.');
      }

      final ref = _storage.ref('drivers/$_uid/photo.jpg');
      final task = ref.putData(
        bytes,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      await task.whenComplete(() {});
      final url = await ref.getDownloadURL();

      setState(() => _photoUrl = url);
    } catch (e) {
      setState(() => _error = 'Photo upload failed: $e');
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _save() async {
    final user = _auth.currentUser;
    if (user == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final name = _nameCtrl.text;
      final phone = _phoneCtrl.text;
      final vehicleColor = _vehicleColorCtrl.text;
      final plate = _plateCtrl.text;

      final profileComplete = _computeProfileComplete(
        name: name,
        phone: phone,
        vehicleType: _vehicleType,
        vehicleColor: vehicleColor,
        plate: plate,
        photoUrl: _photoUrl,
      );

      await _profileRef.set({
        'displayName': name.trim(),
        'phone': phone.trim(),
        'photoUrl': _photoUrl,
        'vehicleType': _vehicleType,
        'vehicleColor': vehicleColor.trim(),
        'plateNumber': plate.trim(),
        'profileComplete': profileComplete,
        // keep verification fields as-is; admin will update
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile saved')));
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() => _error = 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Driver Profile'),
        backgroundColor: _brandCharcoal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: Colors.grey.shade200,
                backgroundImage:
                    _photoUrl == null ? null : NetworkImage(_photoUrl!),
                child:
                    _photoUrl == null
                        ? const Icon(
                          Icons.person,
                          color: _brandCharcoal,
                          size: 30,
                        )
                        : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _uploadingPhoto ? null : _pickAndUploadPhoto,
                  icon:
                      _uploadingPhoto
                          ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : const Icon(Icons.upload),
                  label: Text(
                    _uploadingPhoto
                        ? 'Uploading ${((_photoProgress ?? 0) * 100).toStringAsFixed(0)}%'
                        : 'Upload photo',
                  ),

                  style: ElevatedButton.styleFrom(
                    backgroundColor: _brandPink,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Full name'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _phoneCtrl,
            decoration: const InputDecoration(labelText: 'Phone'),
          ),

          const SizedBox(height: 16),
          const Text(
            'Vehicle',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: _brandCharcoal,
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _vehicleType,
            items: const [
              DropdownMenuItem(value: 'car', child: Text('Car')),
              DropdownMenuItem(value: 'bike', child: Text('Bike')),
              DropdownMenuItem(value: 'tuktuk', child: Text('TukTuk')),
              DropdownMenuItem(value: 'xl', child: Text('XL')),
              DropdownMenuItem(value: 'delivery', child: Text('Delivery')),
            ],
            onChanged: (v) => setState(() => _vehicleType = v ?? 'car'),
            decoration: const InputDecoration(labelText: 'Vehicle type'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _vehicleColorCtrl,
            decoration: const InputDecoration(labelText: 'Vehicle color'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _plateCtrl,
            decoration: const InputDecoration(labelText: 'Plate number'),
          ),

          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],

          const SizedBox(height: 18),
          SizedBox(
            height: 46,
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: _brandPink,
                foregroundColor: Colors.white,
              ),
              child:
                  _saving
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(Colors.white),
                        ),
                      )
                      : const Text('Save'),
            ),
          ),
        ],
      ),
    );
  }
}
