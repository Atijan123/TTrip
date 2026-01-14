import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverDocumentsScreen extends StatefulWidget {
  const DriverDocumentsScreen({super.key});

  @override
  State<DriverDocumentsScreen> createState() => _DriverDocumentsScreenState();
}

class _DriverDocumentsScreenState extends State<DriverDocumentsScreen> {
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;
  final _storage = FirebaseStorage.instance;

  bool _loading = true;
  bool _uploading = false;
  String? _error;

  Map<String, dynamic>? _docData;

  String get _uid => _auth.currentUser!.uid;

  DocumentReference<Map<String, dynamic>> get _profileRef =>
      _db.collection('driverProfiles').doc(_uid);

  @override
  void initState() {
    super.initState();
    _load();
  }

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
      final data = snap.data() ?? {};
      _docData = (data['docs'] as Map?)?.cast<String, dynamic>() ?? {};
    } catch (e) {
      _error = 'Failed to load docs: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _docsComplete(Map<String, dynamic> docs) {
    final a = (docs['licenseUrl'] as String?) ?? '';
    final b = (docs['registrationUrl'] as String?) ?? '';
    final c = (docs['insuranceUrl'] as String?) ?? '';
    return a.isNotEmpty && b.isNotEmpty && c.isNotEmpty;
  }

  Future<void> _pickAndUpload({
    required String fieldKey, // licenseUrl, registrationUrl, insuranceUrl
    required String storageName, // license, registration, insurance
  }) async {
    setState(() {
      _uploading = true;
      _error = null;
    });

    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
        withData: true,
        allowMultiple: false,
      );

      if (res == null || res.files.isEmpty) return;

      final file = res.files.single;
      final bytes = file.bytes;
      if (bytes == null) {
        throw Exception('Could not read selected file bytes.');
      }

      final ext = (file.extension ?? 'bin').toLowerCase();
      final path = 'drivers/$_uid/docs/$storageName.$ext';

      final ref = _storage.ref(path);
      final task = ref.putData(bytes);
      await task.whenComplete(() {});
      final url = await ref.getDownloadURL();

      final updatedDocs = Map<String, dynamic>.from(_docData ?? {});
      updatedDocs[fieldKey] = url;

      final complete = _docsComplete(updatedDocs);

      await _profileRef.set({
        'docs': updatedDocs,
        'docsComplete': complete,
        'verificationStatus': complete ? 'pending' : 'draft',
        'isVerified': false, // admin flips this
        if (complete) 'submittedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      setState(() => _docData = updatedDocs);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              complete
                  ? 'Document uploaded. Verification pending.'
                  : 'Document uploaded.',
            ),
          ),
        );
      }
    } catch (e) {
      setState(() => _error = 'Upload failed: $e');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _openUrl(String url) async {
    final u = Uri.tryParse(url);
    if (u == null) return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  Widget _docTile({
    required String title,
    required String fieldKey,
    required String storageName,
  }) {
    final url = (_docData?[fieldKey] as String?) ?? '';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _brandCharcoal,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    url.isEmpty ? 'Not uploaded' : 'Uploaded',
                    style: TextStyle(
                      fontSize: 12,
                      color: url.isEmpty ? Colors.red : Colors.green,
                    ),
                  ),
                ],
              ),
            ),
            if (url.isNotEmpty)
              IconButton(
                tooltip: 'Open',
                onPressed: _uploading ? null : () => _openUrl(url),
                icon: const Icon(Icons.open_in_new),
              ),
            ElevatedButton(
              onPressed:
                  _uploading
                      ? null
                      : () => _pickAndUpload(
                        fieldKey: fieldKey,
                        storageName: storageName,
                      ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _brandPink,
                foregroundColor: Colors.white,
              ),
              child:
                  _uploading
                      ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(Colors.white),
                        ),
                      )
                      : const Text('Upload'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    final docs = _docData ?? {};
    final complete = _docsComplete(docs);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Driver Documents'),
        backgroundColor: _brandCharcoal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color:
                  complete
                      ? Colors.green.withOpacity(0.08)
                      : Colors.orange.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              complete
                  ? 'All required documents uploaded. Verification is pending (admin must approve).'
                  : 'Upload all required documents to submit for verification.',
              style: const TextStyle(color: _brandCharcoal),
            ),
          ),
          const SizedBox(height: 12),

          _docTile(
            title: 'Driver License (required)',
            fieldKey: 'licenseUrl',
            storageName: 'license',
          ),
          _docTile(
            title: 'Vehicle Registration (required)',
            fieldKey: 'registrationUrl',
            storageName: 'registration',
          ),
          _docTile(
            title: 'Insurance (required)',
            fieldKey: 'insuranceUrl',
            storageName: 'insurance',
          ),

          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
        ],
      ),
    );
  }
}
