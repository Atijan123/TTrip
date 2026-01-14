import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverRateRiderDialog extends StatefulWidget {
  final DocumentSnapshot<Map<String, dynamic>> rideDoc;
  const DriverRateRiderDialog({super.key, required this.rideDoc});

  @override
  State<DriverRateRiderDialog> createState() => _DriverRateRiderDialogState();
}

class _DriverRateRiderDialogState extends State<DriverRateRiderDialog> {
  double _rating = 5;
  final TextEditingController _reviewCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _reviewCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw Exception('Not signed in.');
      }

      final firestore = FirebaseFirestore.instance;
      final rideRef = widget.rideDoc.reference;

      await firestore.runTransaction((tx) async {
        final latestRide = await tx.get(rideRef);
        if (!latestRide.exists) return;

        final data = latestRide.data() as Map<String, dynamic>? ?? {};
        final status = (data['status'] ?? '') as String;

        // Only rate completed rides
        if (status != 'completed') {
          throw Exception('Ride is not completed yet.');
        }

        // Avoid double-rating
        final alreadyRated = (data['driverRating'] as num?) != null;
        if (alreadyRated) return;

        final driverId = data['driverId'] as String?;
        if (driverId != user.uid) {
          throw Exception('You are not assigned to this ride.');
        }

        // Update ride document with driver → rider rating only.
        tx.set(rideRef, {
          'driverRating': _rating,
          'driverFeedback':
              _reviewCtrl.text.trim().isEmpty ? null : _reviewCtrl.text.trim(),
          'driverRatedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() {
        _error = 'Error submitting rating: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rate Rider'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final idx = i + 1;
              final filled = idx <= _rating.round();
              return IconButton(
                onPressed: () => setState(() => _rating = idx.toDouble()),
                icon: Icon(
                  filled ? Icons.star : Icons.star_border,
                  color: Colors.amber,
                ),
              );
            }),
          ),
          Text(
            '${_rating.toStringAsFixed(1)} / 5.0',
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: _brandCharcoal,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _reviewCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Optional feedback',
              hintText: 'Anything the rider did well / issues…',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: const TextStyle(color: Colors.red, fontSize: 12),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed:
              _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Skip'),
        ),
        ElevatedButton(
          onPressed: _submitting ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: _brandPink,
            foregroundColor: Colors.white,
          ),
          child:
              _submitting
                  ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  )
                  : const Text('Submit'),
        ),
      ],
    );
  }
}
