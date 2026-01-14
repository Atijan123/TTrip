import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class RideReceiptScreen extends StatelessWidget {
  final String rideId;

  const RideReceiptScreen({super.key, required this.rideId});

  String _prettyStatus(String status) {
    switch (status) {
      case 'requested':
        return 'Requested';
      case 'accepted':
        return 'Accepted';
      case 'on_the_way':
        return 'Driver on the way';
      case 'arrived':
        return 'Driver arrived';
      case 'started':
        return 'Trip in progress';
      case 'completed':
        return 'Completed';
      case 'cancelled_by_rider':
        return 'Cancelled (by rider)';
      case 'rejected_by_driver':
        return 'Rejected (by driver)';
      case 'no_driver':
        return 'No driver available';
      default:
        return status;
    }
  }

  String _prettyPaymentMethod(String method) {
    switch (method) {
      case 'cash':
        return 'Cash';
      case 'mobile_money':
        return 'Mobile money';
      case 'card':
        return 'Card';
      default:
        return method;
    }
  }

  String _prettyPaymentStatus(String status) {
    switch (status) {
      case 'pending':
        return 'Pending';
      case 'paid':
        return 'Paid';
      case 'cash_collected':
        return 'Cash collected';
      case 'failed':
        return 'Failed';
      default:
        return status;
    }
  }

  Future<void> _markCashPaid(
    BuildContext context,
    DocumentReference rideRef,
  ) async {
    try {
      await rideRef.set({
        'paymentStatus': 'paid',
        'paidAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Marked as paid ✅')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to update payment: $e')));
      }
    }
  }

  Widget _line(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: _brandCharcoal,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: _brandCharcoal, height: 1.25),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rideRef = FirebaseFirestore.instance.collection('rides').doc(rideId);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      appBar: AppBar(
        title: const Text('Trip receipt'),
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        elevation: 0,
      ),
      body: SafeArea(
        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: rideRef.snapshots(),
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text('Error: ${snap.error}'));
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final data = snap.data!.data();
            if (data == null) {
              return const Center(child: Text('Receipt not found.'));
            }

            final status = (data['status'] ?? '') as String;
            final paymentMethod = (data['paymentMethod'] ?? 'cash') as String;
            final paymentStatus =
                (data['paymentStatus'] ?? 'pending') as String;

            final pickup =
                (data['pickupLocation']?['address'] ?? 'Pickup') as String;
            final dropoff =
                (data['dropoffLocation']?['address'] ?? 'Destination')
                    as String;

            final fare = (data['estimatedFare'] as num?)?.toDouble() ?? 0.0;
            final serviceType = (data['serviceType'] ?? '') as String;

            final driverId = data['driverId'] as String?;
            final driverEarnings = (data['driverEarnings'] as num?)?.toDouble();
            final platformCommission =
                (data['platformCommission'] as num?)?.toDouble();

            final canMarkPaid =
                status == 'completed' &&
                paymentMethod == 'cash' &&
                paymentStatus != 'paid';

            return Padding(
              padding: const EdgeInsets.all(16),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.04),
                      blurRadius: 14,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ListView(
                  children: [
                    // Header
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _brandPink.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.receipt_long,
                                size: 16,
                                color: _brandPink,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                serviceType.isEmpty
                                    ? 'TTRIP'
                                    : serviceType.toUpperCase(),
                                style: const TextStyle(
                                  color: _brandPink,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _prettyStatus(status),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _brandCharcoal,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),
                    _line('Ride ID', rideId),
                    _line('Pickup', pickup),
                    _line('Dropoff', dropoff),
                    _line('Fare', 'D ${fare.toStringAsFixed(0)}'),

                    const Divider(height: 24),

                    _line(
                      'Payment method',
                      _prettyPaymentMethod(paymentMethod),
                    ),
                    _line(
                      'Payment status',
                      _prettyPaymentStatus(paymentStatus),
                    ),

                    if (driverId != null)
                      _line('Driver', driverId.substring(0, 6) + '…'),

                    if (driverEarnings != null) ...[
                      const SizedBox(height: 6),
                      _line(
                        'Driver earnings',
                        'D ${driverEarnings.toStringAsFixed(0)}',
                      ),
                    ],
                    if (platformCommission != null)
                      _line(
                        'Platform fee',
                        'D ${platformCommission.toStringAsFixed(0)}',
                      ),

                    const SizedBox(height: 14),

                    if (canMarkPaid)
                      SizedBox(
                        height: 46,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('Mark cash paid'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _brandPink,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () => _markCashPaid(context, rideRef),
                        ),
                      ),

                    if (!canMarkPaid)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF4F4F6),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Text(
                          'This receipt is read-only for now.\n'
                          'Cash payments can be marked as paid after completion.',
                          style: TextStyle(color: _brandCharcoal, height: 1.25),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
