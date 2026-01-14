import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:rider_app/driver/driver_trip_details_screen.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverHistoryScreen extends StatefulWidget {
  const DriverHistoryScreen({super.key});

  @override
  State<DriverHistoryScreen> createState() => _DriverHistoryScreenState();
}

class _DriverHistoryScreenState extends State<DriverHistoryScreen> {
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  // Filters: all | completed | cancelled
  String _filter = 'all';

  Stream<QuerySnapshot<Map<String, dynamic>>> _driverRidesStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    // NOTE: No orderBy here (avoids composite index headaches).
    // We sort client-side by createdAt/updatedAt.
    return _db
        .collection('rides')
        .where('driverId', isEqualTo: user.uid)
        .limit(200)
        .snapshots();
  }

  bool _matchesFilter(String status) {
    if (_filter == 'all') return true;

    if (_filter == 'completed') {
      return status == 'completed';
    }

    if (_filter == 'cancelled') {
      return status == 'cancelled_by_rider' ||
          status == 'cancelled_by_driver' ||
          status == 'rejected_by_driver' ||
          status == 'no_driver';
    }

    return true;
  }

  DateTime _tsToDate(dynamic ts) {
    if (ts is Timestamp) return ts.toDate();
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  String _formatMoney(num? v) {
    final n = (v ?? 0).toDouble();
    return 'D ${n.toStringAsFixed(0)}';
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
        return 'In trip';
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

  Widget _chip(String key, String label) {
    final selected = _filter == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: _brandPink,
      labelStyle: TextStyle(
        color: selected ? Colors.white : _brandCharcoal,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
      ),
      onSelected: (_) => setState(() => _filter = key),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;

    if (user == null) {
      return const Scaffold(body: Center(child: Text('Not signed in')));
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      appBar: AppBar(
        title: const Text('Trip History'),
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        elevation: 0.5,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _driverRidesStream(),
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

          final docs = snapshot.data!.docs;

          // sort newest first (prefer completedAt, then updatedAt, then createdAt)
          docs.sort((a, b) {
            final ad = a.data();
            final bd = b.data();
            final aKey = _tsToDate(
              ad['completedAt'] ?? ad['updatedAt'] ?? ad['createdAt'],
            );
            final bKey = _tsToDate(
              bd['completedAt'] ?? bd['updatedAt'] ?? bd['createdAt'],
            );
            return bKey.compareTo(aKey);
          });

          // apply filter
          final filtered = <DocumentSnapshot<Map<String, dynamic>>>[];
          for (final d in docs) {
            final data = d.data();
            final status = (data['status'] ?? '') as String;
            if (_matchesFilter(status)) filtered.add(d);
          }

          // summary totals (on filtered list)
          int completedCount = 0;
          double totalEarnings = 0;

          for (final d in filtered) {
            final data = d.data();
            final status = (data?['status'] ?? '') as String;

            if (status == 'completed') {
              completedCount += 1;

              final fare = (data?['estimatedFare'] as num?)?.toDouble() ?? 0;
              final driverEarnings =
                  (data?['driverEarnings'] as num?)?.toDouble();

              // fallback: if older rides don't have driverEarnings, estimate 80%
              totalEarnings += (driverEarnings ?? (fare * 0.8));
            }
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            children: [
              // Filter chips
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip('all', 'All'),
                  _chip('completed', 'Completed'),
                  _chip('cancelled', 'Cancelled'),
                ],
              ),

              const SizedBox(height: 12),

              // Summary card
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
                    Expanded(
                      child: _statTile(
                        title: 'Completed',
                        value: completedCount.toString(),
                        icon: Icons.check_circle_outline,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _statTile(
                        title: 'Earnings',
                        value: _formatMoney(totalEarnings),
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              if (filtered.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Text(
                    'No trips found yet.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),

// Ride cards
for (final d in filtered) ...[
  const SizedBox(height: 10),
  InkWell(
    borderRadius: BorderRadius.circular(18),
    onTap: () {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DriverTripDetailsScreen(rideId: d.id),
        ),
      );
    },
    child: _rideCard(d),
  ),
],
            ],
          );
        },
      ),
    );
  }

  Widget _statTile({
    required String title,
    required String value,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7FA),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Row(
        children: [
          Icon(icon, color: _brandCharcoal),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _brandCharcoal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rideCard(DocumentSnapshot<Map<String, dynamic>> snap) {
    final data = snap.data() ?? {};

    final status = (data['status'] ?? '') as String;
    final serviceType = ((data['serviceType'] ?? '') as String).toUpperCase();

    final pickup = (data['pickupLocation']?['address'] ?? 'Pickup') as String;
    final dropoff =
        (data['dropoffLocation']?['address'] ?? 'Destination') as String;

    final fare = (data['estimatedFare'] as num?)?.toDouble();
    final driverEarnings = (data['driverEarnings'] as num?)?.toDouble();
    final paymentMethod = (data['paymentMethod'] ?? 'cash') as String;
    final paymentStatus = (data['paymentStatus'] ?? 'pending') as String;

    final when = _tsToDate(
      data['completedAt'] ?? data['updatedAt'] ?? data['createdAt'],
    );

    final earningsToShow =
        (status == 'completed') ? (driverEarnings ?? ((fare ?? 0) * 0.8)) : 0.0;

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
          // top row: service + status + date
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _brandPink.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.local_taxi, size: 14, color: _brandPink),
                    const SizedBox(width: 4),
                    Text(
                      serviceType.isEmpty ? 'TTRIP' : serviceType,
                      style: const TextStyle(
                        fontSize: 11,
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
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: _statusColor(status).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _prettyStatus(status),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _statusColor(status),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          Text(
            pickup,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: _brandCharcoal,
            ),
          ),
          const SizedBox(height: 3),
          Text(dropoff, style: TextStyle(color: Colors.grey[700])),

          const SizedBox(height: 10),

          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _miniPill('Fare', _formatMoney(fare)),
              _miniPill(
                'Earnings',
                status == 'completed' ? _formatMoney(earningsToShow) : '—',
              ),
              _miniPill('Pay', paymentMethod),
              _miniPill('Status', paymentStatus),
            ],
          ),

          const SizedBox(height: 10),

          Text(
            'Updated: ${when.toLocal()}',
            style: TextStyle(fontSize: 12, color: Colors.grey[700]),
          ),
        ],
      ),
    );
  }

  Widget _miniPill(String k, String v) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7FA),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Text(
        '$k: $v',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: _brandCharcoal,
        ),
      ),
    );
  }
}
