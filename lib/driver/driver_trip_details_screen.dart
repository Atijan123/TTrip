import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverTripDetailsScreen extends StatelessWidget {
  final String rideId;

  const DriverTripDetailsScreen({super.key, required this.rideId});

  String _formatMoney(num? v) {
    final n = (v ?? 0).toDouble();
    return 'D ${n.toStringAsFixed(0)}';
  }

  DateTime _tsToDate(dynamic ts) {
    if (ts is Timestamp) return ts.toDate();
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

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
        return 'Trip started';
      case 'completed':
        return 'Completed';
      case 'cancelled_by_rider':
        return 'Cancelled by rider';
      case 'cancelled_by_driver':
        return 'Cancelled by driver';
      case 'rejected_by_driver':
        return 'Rejected';
      case 'no_driver':
        return 'No driver';
      default:
        return status;
    }
  }

  Color _statusColor(String status) {
    if (status == 'completed') return Colors.green;
    if (status.contains('cancelled') || status.contains('rejected')) {
      return Colors.redAccent;
    }
    return Colors.orange;
  }

  @override
  Widget build(BuildContext context) {
    final rideRef = FirebaseFirestore.instance.collection('rides').doc(rideId);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      appBar: AppBar(
        title: const Text('Trip Details'),
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        elevation: 0.5,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: rideRef.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Error: ${snapshot.error}',
                style: const TextStyle(color: Colors.red),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!.data();
          if (data == null) {
            return const Center(child: Text('Trip not found'));
          }

          final status = (data['status'] ?? '') as String;

          final serviceType =
              ((data['serviceType'] ?? '') as String).toUpperCase();
          final riderId = (data['riderId'] ?? '') as String;
          final driverId = (data['driverId'] ?? '') as String;

          final pickup =
              (data['pickupLocation']?['address'] ?? 'Pickup') as String;
          final dropoff =
              (data['dropoffLocation']?['address'] ?? 'Destination') as String;

          final estimatedFare =
              (data['estimatedFare'] as num?)?.toDouble() ?? 0;

          // If older docs don't have these, we compute a fallback
          final driverEarnings =
              (data['driverEarnings'] as num?)?.toDouble() ??
              (estimatedFare * 0.8);
          final platformCommission =
              (data['platformCommission'] as num?)?.toDouble() ??
              (estimatedFare * 0.2);

          final paymentMethod = (data['paymentMethod'] ?? 'cash') as String;
          final paymentStatus = (data['paymentStatus'] ?? 'pending') as String;

          final createdAt = _tsToDate(data['createdAt']);
          final updatedAt = _tsToDate(data['updatedAt']);
          final completedAt = _tsToDate(data['completedAt']);

          final riderRating =
              (data['driverRating'] as num?)?.toDouble(); // driver -> rider
          final riderFeedback = (data['driverFeedback'] ?? '') as String;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            children: [
              // Header card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _brandPink.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.local_taxi,
                            size: 16,
                            color: _brandPink,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            serviceType.isEmpty ? 'TTRIP' : serviceType,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _brandPink,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _statusColor(status).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _prettyStatus(status),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _statusColor(status),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Route card
              _card(
                title: 'Route',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _rowKV('Pickup', pickup),
                    const Divider(height: 18),
                    _rowKV('Dropoff', dropoff),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Receipt breakdown
              _card(
                title: 'Receipt',
                child: Column(
                  children: [
                    _rowMoney('Estimated fare', _formatMoney(estimatedFare)),
                    const SizedBox(height: 8),
                    _rowMoney('Driver earnings', _formatMoney(driverEarnings)),
                    const SizedBox(height: 8),
                    _rowMoney(
                      'Platform commission',
                      _formatMoney(platformCommission),
                    ),
                    const Divider(height: 18),
                    _rowKV('Payment method', paymentMethod),
                    const SizedBox(height: 8),
                    _rowKV('Payment status', paymentStatus),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // IDs + timestamps
              _card(
                title: 'Trip meta',
                child: Column(
                  children: [
                    _rowKV('Ride ID', rideId),
                    const SizedBox(height: 8),
                    _rowKV('Rider ID', riderId.isEmpty ? '—' : riderId),
                    const SizedBox(height: 8),
                    _rowKV('Driver ID', driverId.isEmpty ? '—' : driverId),
                    const Divider(height: 18),
                    _rowKV('Created', createdAt.toLocal().toString()),
                    const SizedBox(height: 8),
                    _rowKV('Updated', updatedAt.toLocal().toString()),
                    if (status == 'completed') ...[
                      const SizedBox(height: 8),
                      _rowKV('Completed', completedAt.toLocal().toString()),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Driver -> rider rating (if you collected it)
              _card(
                title: 'Rider rating (by you)',
                child:
                    (riderRating == null)
                        ? Text(
                          'Not rated yet.',
                          style: TextStyle(color: Colors.grey[700]),
                        )
                        : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  color: Colors.amber,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  riderRating.toStringAsFixed(1),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: _brandCharcoal,
                                  ),
                                ),
                              ],
                            ),
                            if (riderFeedback.trim().isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                riderFeedback,
                                style: const TextStyle(
                                  color: _brandCharcoal,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _card({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: _brandCharcoal,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _rowKV(String k, String v) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            k,
            style: TextStyle(
              color: Colors.grey[700],
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            v,
            style: const TextStyle(
              color: _brandCharcoal,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _rowMoney(String k, String v) {
    return Row(
      children: [
        Expanded(
          child: Text(
            k,
            style: TextStyle(
              color: Colors.grey[700],
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          v,
          style: const TextStyle(
            color: _brandCharcoal,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}
