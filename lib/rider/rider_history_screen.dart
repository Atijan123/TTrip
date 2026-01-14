import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'ride_receipt_screen.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class RiderHistoryScreen extends StatelessWidget {
  const RiderHistoryScreen({super.key});

  String _prettyStatus(String status) {
    switch (status) {
      case 'requested':
        return 'Requested';
      case 'accepted':
        return 'Accepted';
      case 'on_the_way':
        return 'On the way';
      case 'arrived':
        return 'Arrived';
      case 'started':
        return 'Started';
      case 'completed':
        return 'Completed';
      case 'cancelled_by_rider':
        return 'Cancelled';
      case 'no_driver':
        return 'No driver';
      default:
        return status;
    }
  }

  String _prettyPayment(String method) {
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

  Color _chipColor(String status) {
    if (status == 'completed') return Colors.green;
    if (status == 'cancelled_by_rider') return Colors.red;
    if (status == 'no_driver') return Colors.orange;
    return _brandCharcoal;
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      appBar: AppBar(
        title: const Text('My trips'),
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        elevation: 0,
      ),
      body: SafeArea(
        child:
            user == null
                ? const Center(child: Text('Not signed in'))
                : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream:
                      FirebaseFirestore.instance
                          .collection('rides')
                          .where('riderId', isEqualTo: user.uid)
                          .orderBy('createdAt', descending: true)
                          .snapshots(),
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(child: Text('Error: ${snap.error}'));
                    }
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final docs = snap.data!.docs;
                    if (docs.isEmpty) {
                      return const Center(child: Text('No trips yet.'));
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: docs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, i) {
                        final d = docs[i];
                        final data = d.data();

                        final status = (data['status'] ?? '') as String;
                        final serviceType =
                            (data['serviceType'] ?? 'ttrip') as String;

                        final fare =
                            (data['estimatedFare'] as num?)?.toDouble() ?? 0.0;

                        final paymentMethod =
                            (data['paymentMethod'] ?? 'cash') as String;
                        final paymentStatus =
                            (data['paymentStatus'] ?? 'pending') as String;

                        final pickup =
                            (data['pickupLocation']?['address'] ?? 'Pickup')
                                as String;
                        final dropoff =
                            (data['dropoffLocation']?['address'] ??
                                    'Destination')
                                as String;

                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.03),
                                blurRadius: 10,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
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
                                    child: Text(
                                      serviceType.toUpperCase(),
                                      style: const TextStyle(
                                        color: _brandPink,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _chipColor(
                                        status,
                                      ).withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      _prettyStatus(status),
                                      style: TextStyle(
                                        color: _chipColor(status),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                pickup,
                                style: const TextStyle(
                                  color: _brandCharcoal,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                dropoff,
                                style: TextStyle(color: Colors.grey[700]),
                              ),

                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Text(
                                    'D ${fare.toStringAsFixed(0)}',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                      color: _brandCharcoal,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${_prettyPayment(paymentMethod)} • ${_prettyPaymentStatus(paymentStatus)}',
                                    style: TextStyle(
                                      color: Colors.grey[700],
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                height: 42,
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.receipt_long),
                                  label: const Text('Receipt'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: _brandCharcoal,
                                    side: BorderSide(
                                      color: Colors.grey.shade300,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder:
                                            (_) =>
                                                RideReceiptScreen(rideId: d.id),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
      ),
    );
  }
}
