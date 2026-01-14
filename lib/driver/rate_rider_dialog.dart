import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

/// Driver -> Rider rating dialog.
///
/// Writes:
/// - rides/{rideId}.driverRating/driverFeedback/driverRatedAt
class RateRiderDialog extends StatefulWidget {
  final String rideId;
  final String riderId;
  final String driverId;

  const RateRiderDialog({
    super.key,
    required this.rideId,
    required this.riderId,
    required this.driverId,
  });

  @override
  State<RateRiderDialog> createState() => _RateRiderDialogState();
}

class _RateRiderDialogState extends State<RateRiderDialog> {
  double _rating = 3.0;
  final _feedbackCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _feedbackCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() => _error = 'Not signed in.');
      return;
    }

    if (_rating <= 0) {
      setState(() => _error = 'Please select a rating.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final fs = FirebaseFirestore.instance;
      final rideRef = fs.collection('rides').doc(widget.rideId);

      await fs.runTransaction((tx) async {
        final rideSnap = await tx.get(rideRef);
        if (!rideSnap.exists) throw Exception('Ride not found');

        final ride = rideSnap.data() as Map<String, dynamic>;
        final status = (ride['status'] ?? '') as String;
        if (status != 'completed') {
          throw Exception('Ride is not completed yet.');
        }

        final driverId = ride['driverId'] as String?;
        if (driverId != user.uid) {
          throw Exception('You are not assigned to this ride.');
        }

        if (ride['driverRating'] != null) return;

        tx.set(rideRef, {
          'driverRating': _rating,
          'driverFeedback': _feedbackCtrl.text.trim(),
          'driverRatedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      if (mounted) Navigator.of(context).pop(true);
    } catch (e, st) {
      debugPrint('Rate rider failed: $e\n$st');
      if (mounted) setState(() => _error = 'Error submitting rating: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF6F8),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Rate Rider',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: _brandCharcoal,
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(5, (i) {
                      final idx = i + 1;
                      final filled = _rating >= idx;
                      return IconButton(
                        tooltip: '$idx star',
                        onPressed:
                            _submitting
                                ? null
                                : () =>
                                    setState(() => _rating = idx.toDouble()),
                        icon: Icon(
                          filled ? Icons.star : Icons.star_border,
                          color: Colors.amber,
                          size: 30,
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
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Optional feedback',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _brandCharcoal,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _feedbackCtrl,
              enabled: !_submitting,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'e.g. polite, on time, respectful',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _submitting ? null : () => Navigator.pop(context),
                  child: const Text(
                    'Skip',
                    style: TextStyle(
                      color: _brandPink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _brandPink,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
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
            ),
          ],
        ),
      ),
    );
  }
}
