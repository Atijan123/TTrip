import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverPayoutsScreen extends StatefulWidget {
  const DriverPayoutsScreen({super.key});

  @override
  State<DriverPayoutsScreen> createState() => _DriverPayoutsScreenState();
}

class _DriverPayoutsScreenState extends State<DriverPayoutsScreen> {
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  bool _requesting = false;
  String? _error;

  static const double _minPayoutAmount = 50; // tweak later

  DateTime _startOfWeek(DateTime d) {
    final x = DateTime(d.year, d.month, d.day);
    final delta = x.weekday - DateTime.monday; // monday start
    return x.subtract(Duration(days: delta));
  }

  String _periodKey(DateTime start) {
    // Example: 2025-12-16 (week start date as key)
    return '${start.year.toString().padLeft(4, '0')}-'
        '${start.month.toString().padLeft(2, '0')}-'
        '${start.day.toString().padLeft(2, '0')}';
  }

  double _rideDriverEarnings(Map<String, dynamic> data) {
    final de = (data['driverEarnings'] as num?)?.toDouble();
    if (de != null) return de;

    final fare = (data['estimatedFare'] as num?)?.toDouble() ?? 0;
    return fare * 0.8; // fallback if you didn’t store driverEarnings
  }

  DateTime _rideCompletedAt(Map<String, dynamic> data) {
    // Prefer completedAt, otherwise updatedAt
    final c = data['completedAt'];
    if (c is Timestamp) return c.toDate();

    final u = data['updatedAt'];
    if (u is Timestamp) return u.toDate();

    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _completedRidesStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    // Equality filters only (no orderBy) -> avoids composite index requirements.
    return _db
        .collection('rides')
        .where('driverId', isEqualTo: user.uid)
        .where('status', isEqualTo: 'completed')
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _payoutRequestsStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    return _db
        .collection('payoutRequests')
        .where('driverId', isEqualTo: user.uid)
        .where('status', whereIn: ['requested', 'processing'])
        .snapshots();
  }

  Future<void> _requestPayout({
    required DateTime periodStart,
    required DateTime periodEnd,
    required double amount,
    required String periodKey,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;

    if (amount < _minPayoutAmount) {
      setState(
        () =>
            _error =
                'Minimum payout is D ${_minPayoutAmount.toStringAsFixed(0)}',
      );
      return;
    }

    setState(() {
      _requesting = true;
      _error = null;
    });

    try {
      await _db.collection('payoutRequests').add({
        'driverId': user.uid,
        'amount': amount,
        'currency': 'GMD',
        'periodKey': periodKey,
        'periodStart': Timestamp.fromDate(periodStart),
        'periodEnd': Timestamp.fromDate(periodEnd),
        'status': 'requested', // requested -> processing -> paid
        'method': 'manual_placeholder', // later: momo/bank/card
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payout request submitted')),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Error requesting payout: $e');
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  String _money(double v) => 'D ${v.toStringAsFixed(0)}';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final thisWeekStart = _startOfWeek(now);
    final thisWeekEnd = thisWeekStart.add(const Duration(days: 7));

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      appBar: AppBar(
        title: const Text('Payouts'),
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        elevation: 0.5,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _completedRidesStream(),
        builder: (context, ridesSnap) {
          if (ridesSnap.hasError) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Error: ${ridesSnap.error}',
                style: const TextStyle(color: Colors.red),
              ),
            );
          }
          if (!ridesSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          // Build weekly totals (last 8 weeks)
          final Map<String, double> weekTotals = {};
          final Map<String, DateTime> weekStartByKey = {};

          for (final d in ridesSnap.data!.docs) {
            final data = d.data();
            final completedAt = _rideCompletedAt(data);
            if (completedAt.year < 2001) continue;

            final ws = _startOfWeek(completedAt);
            final key = _periodKey(ws);

            weekStartByKey[key] = ws;
            weekTotals[key] =
                (weekTotals[key] ?? 0) + _rideDriverEarnings(data);
          }

          // Create ordered list of weeks: this week -> older
          final weeks = List<DateTime>.generate(8, (i) {
            return thisWeekStart.subtract(Duration(days: 7 * i));
          });

          final List<_WeekRow> rows =
              weeks.map((ws) {
                final key = _periodKey(ws);
                final total = weekTotals[key] ?? 0;
                return _WeekRow(
                  key: key,
                  start: ws,
                  end: ws.add(const Duration(days: 7)),
                  total: total,
                );
              }).toList();

          final thisWeek = rows.first;

          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _payoutRequestsStream(),
            builder: (context, reqSnap) {
              final activeRequests = reqSnap.data?.docs ?? [];

              bool hasActiveForThisWeek = false;
              for (final r in activeRequests) {
                final data = r.data();
                if ((data['periodKey'] as String?) == thisWeek.key) {
                  hasActiveForThisWeek = true;
                  break;
                }
              }

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                children: [
                  _card(
                    title: 'This week',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _money(thisWeek.total),
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            color: _brandCharcoal,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${thisWeek.start.toLocal().toString().substring(0, 10)}'
                          ' → '
                          '${thisWeek.end.toLocal().toString().substring(0, 10)}',
                          style: TextStyle(color: Colors.grey[700]),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            icon: const Icon(Icons.payments_outlined),
                            label: Text(
                              hasActiveForThisWeek
                                  ? 'Payout already requested'
                                  : 'Request payout',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed:
                                (_requesting ||
                                        hasActiveForThisWeek ||
                                        thisWeek.total < _minPayoutAmount)
                                    ? null
                                    : () => _requestPayout(
                                      periodStart: thisWeek.start,
                                      periodEnd: thisWeek.end,
                                      amount: thisWeek.total,
                                      periodKey: thisWeek.key,
                                    ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _brandPink,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Colors.grey[300],
                              disabledForegroundColor: Colors.grey[700],
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Minimum payout: D ${_minPayoutAmount.toStringAsFixed(0)} • '
                          'This is a placeholder (no real money transfer yet).',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[700],
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: const TextStyle(
                              color: Colors.red,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  _card(
                    title: 'Weekly earnings (last 8 weeks)',
                    child: Column(
                      children:
                          rows.map((w) {
                            final isThis = w.key == thisWeek.key;
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      isThis
                                          ? 'This week'
                                          : w.start
                                              .toLocal()
                                              .toString()
                                              .substring(0, 10),
                                      style: TextStyle(
                                        fontWeight:
                                            isThis
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                        color: _brandCharcoal,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _money(w.total),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: _brandCharcoal,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                    ),
                  ),

                  const SizedBox(height: 12),

                  _card(
                    title: 'Active payout requests',
                    child:
                        (activeRequests.isEmpty)
                            ? Text(
                              'No active payout requests.',
                              style: TextStyle(color: Colors.grey[700]),
                            )
                            : Column(
                              children:
                                  activeRequests.map((d) {
                                    final data = d.data();
                                    final amount =
                                        (data['amount'] as num?)?.toDouble() ??
                                        0;
                                    final status =
                                        (data['status'] ?? '') as String;
                                    final pk =
                                        (data['periodKey'] ?? '') as String;

                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              'Week $pk',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                color: _brandCharcoal,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            _money(amount),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              color: _brandCharcoal,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color:
                                                  status == 'processing'
                                                      ? Colors.orange
                                                          .withOpacity(0.15)
                                                      : _brandPink.withOpacity(
                                                        0.12,
                                                      ),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              status.toUpperCase(),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color:
                                                    status == 'processing'
                                                        ? Colors.orange[800]
                                                        : _brandPink,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                            ),
                  ),
                ],
              );
            },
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
              fontWeight: FontWeight.w900,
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
}

class _WeekRow {
  final String key;
  final DateTime start;
  final DateTime end;
  final double total;

  _WeekRow({
    required this.key,
    required this.start,
    required this.end,
    required this.total,
  });
}
