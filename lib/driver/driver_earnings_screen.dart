import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:rider_app/driver/driver_rate_rider_dialog.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverEarningsScreen extends StatelessWidget {
  const DriverEarningsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Earnings'),
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        elevation: 0,
      ),
      backgroundColor: const Color(0xFFF6F6F8),
      body:
          user == null
              ? const Center(child: Text('Not signed in'))
              : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                // 🔴 IMPORTANT: only ONE where, NO orderBy here
                stream:
                    FirebaseFirestore.instance
                        .collection('rides')
                        .where('driverId', isEqualTo: user.uid)
                        .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text(
                        'Error loading earnings: ${snapshot.error}',
                        style: const TextStyle(color: Colors.red),
                      ),
                    );
                  }

                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final docs = snapshot.data!.docs;

                  // ✅ Filter & sort on the CLIENT – no extra Firestore indexes needed
                  final completed =
                      docs.where((doc) {
                          final data = doc.data();
                          final status = data['status']?.toString() ?? '';
                          return status == 'completed';
                        }).toList()
                        ..sort((a, b) {
                          DateTime da =
                              _toDate(
                                a.data()['completedAt'] ??
                                    a.data()['createdAt'],
                              ) ??
                              DateTime.fromMillisecondsSinceEpoch(0);
                          DateTime db =
                              _toDate(
                                b.data()['completedAt'] ??
                                    b.data()['createdAt'],
                              ) ??
                              DateTime.fromMillisecondsSinceEpoch(0);
                          return db.compareTo(da); // newest first
                        });

                  final now = DateTime.now();
                  final startOfToday = DateTime(now.year, now.month, now.day);
                  final startOfWeek = startOfToday.subtract(
                    Duration(days: startOfToday.weekday - 1),
                  );

                  double todayTotal = 0;
                  double weekTotal = 0;
                  double allTimeTotal = 0;

                  for (final doc in completed) {
                    final data = doc.data();
                    final dt =
                        _toDate(data['completedAt'] ?? data['createdAt']) ??
                        DateTime.fromMillisecondsSinceEpoch(0);

                    final fare =
                        (data['estimatedFare'] as num?)?.toDouble() ?? 0.0;
                    final driverEarnings =
                        (data['driverEarnings'] as num?)?.toDouble() ??
                        fare * 0.8; // fallback

                    allTimeTotal += driverEarnings;
                    if (!dt.isBefore(startOfToday)) {
                      todayTotal += driverEarnings;
                    }
                    if (!dt.isBefore(startOfWeek)) {
                      weekTotal += driverEarnings;
                    }
                  }

return ListView.builder(
  padding: const EdgeInsets.all(12),
  itemCount: completed.length,
  itemBuilder: (context, index) => _buildTripTile(context, completed[index]),
);
                },
              ),
    );
  }
}

/// Safe conversion for Timestamp / DateTime / null
DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}

class _SummaryCard extends StatelessWidget {
  final double todayTotal;
  final double weekTotal;
  final double allTimeTotal;
  final int tripCount;

  const _SummaryCard({
    required this.todayTotal,
    required this.weekTotal,
    required this.allTimeTotal,
    required this.tripCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Earnings summary',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: _brandCharcoal,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _summaryItem('Today', todayTotal),
              const SizedBox(width: 12),
              _summaryItem('This week', weekTotal),
              const SizedBox(width: 12),
              _summaryItem('All time', allTimeTotal, showTrips: tripCount),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(String label, double amount, {int? showTrips}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF5F7),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
            const SizedBox(height: 4),
            Text(
              'D ${amount.toStringAsFixed(0)}',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: _brandCharcoal,
              ),
            ),
            if (showTrips != null)
              Text(
                '$showTrips trips',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
          ],
        ),
      ),
    );
  }
}

Widget _buildTripTile(
  BuildContext context,
  DocumentSnapshot<Map<String, dynamic>> doc,
) {
  final data = doc.data() ?? {};
  final fare = ((data['estimatedFare'] ?? 0) as num).toDouble();
  final driverEarnings =
      ((data['driverEarnings'] ?? (fare * 0.8)) as num).toDouble();

  final pickup = (data['pickupLocation']?['address'] ?? 'Pickup') as String;
  final dropoff = (data['dropoffLocation']?['address'] ?? 'Dropoff') as String;

  final driverRating = (data['driverRating'] as num?)?.toDouble();
  final driverRated = driverRating != null;

  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.03),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Row(
      children: [
        const Icon(Icons.check_circle, color: Colors.green),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$pickup → $dropoff',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'Earned: D ${driverEarnings.toStringAsFixed(0)}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              if (driverRating != null) ...[
                const SizedBox(height: 4),
                Text(
                  'You rated rider: ${driverRating.toStringAsFixed(1)}★',
                  style: const TextStyle(fontSize: 12, color: _brandCharcoal),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        if (!driverRated)
          TextButton(
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => DriverRateRiderDialog(rideDoc: doc),
              );
            },
            child: const Text(
              'Rate rider',
              style: TextStyle(color: _brandPink, fontWeight: FontWeight.w600),
            ),
          )
        else
          const Text(
            'Rated',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
      ],
    ),
  );
}

class _TripTile extends StatelessWidget {
  final String pickup;
  final String dropoff;
  final double fare;
  final DateTime dateTime;
  final String paymentStatus;

  const _TripTile({
    required this.pickup,
    required this.dropoff,
    required this.fare,
    required this.dateTime,
    required this.paymentStatus,
  });

  @override
  Widget build(BuildContext context) {
    final dateString =
        '${dateTime.day.toString().padLeft(2, '0')}/'
        '${dateTime.month.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:'
        '${dateTime.minute.toString().padLeft(2, '0')}';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _brandPink.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.local_taxi, size: 18, color: _brandPink),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$pickup → $dropoff',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  dateString,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'D ${fare.toStringAsFixed(0)}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _brandCharcoal,
                ),
              ),
              Text(
                paymentStatus,
                style: TextStyle(
                  fontSize: 11,
                  color:
                      paymentStatus.contains('paid')
                          ? Colors.green
                          : Colors.orange,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
