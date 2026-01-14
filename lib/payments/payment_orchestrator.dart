import 'package:cloud_firestore/cloud_firestore.dart';

import 'payment_models.dart';

class PaymentOrchestrator {
  final FirebaseFirestore _fs;
  PaymentOrchestrator({FirebaseFirestore? firestore})
    : _fs = firestore ?? FirebaseFirestore.instance;

  /// Finalizes payment + ledger records when a trip is completed.
  /// Call this AFTER you set ride status to 'completed'.
  Future<void> finalizePaymentForCompletedRide({
    required String rideId,
    double driverSplit = 0.80, // 80% driver, 20% platform
    String currency = 'GMD',
  }) async {
    final rideRef = _fs.collection('rides').doc(rideId);
    final payRef = _fs.collection('payments').doc(rideId);

    await _fs.runTransaction((tx) async {
      final rideSnap = await tx.get(rideRef);
      if (!rideSnap.exists) throw Exception('Ride not found');

      final ride = rideSnap.data() as Map<String, dynamic>;

      final status = (ride['status'] ?? '') as String;
      if (status != 'completed') {
        throw Exception('Ride not completed yet.');
      }

      final method = (ride['paymentMethod'] ?? PaymentMethod.cash) as String;
      final existingPayStatus =
          (ride['paymentStatus'] ?? PaymentStatus.pending) as String;

      // Prevent double-finalization
      if (existingPayStatus == PaymentStatus.paid ||
          existingPayStatus == PaymentStatus.cashCollected) {
        return;
      }

      final riderId = ride['riderId'] as String?;
      final driverId = ride['driverId'] as String?;
      if (riderId == null) throw Exception('Ride missing riderId');
      if (driverId == null) throw Exception('Ride missing driverId');

      final fareNum = (ride['estimatedFare'] as num?) ?? 0;
      final fare = fareNum.toDouble();

      final driverEarnings = fare * driverSplit;
      final platformCommission = fare - driverEarnings;

      // MVP: mobile_money + card are treated as "paid" (mock)
      // cash becomes "cash_collected"
      final paymentStatus =
          (method == PaymentMethod.cash)
              ? PaymentStatus.cashCollected
              : PaymentStatus.paid;

      final provider =
          (method == PaymentMethod.cash)
              ? 'cash'
              : (method == PaymentMethod.mobileMoney
                  ? 'mock_mobile_money'
                  : 'mock_card');

      final now = FieldValue.serverTimestamp();

      // 1) Update ride payment fields (and store computed earnings)
      tx.set(rideRef, {
        'paymentStatus': paymentStatus,
        'currency': currency,
        'driverEarnings': driverEarnings,
        'platformCommission': platformCommission,
        'paidAt': now,
        'updatedAt': now,
      }, SetOptions(merge: true));

      // 2) Create/merge payment record
      tx.set(payRef, {
        'rideId': rideId,
        'riderId': riderId,
        'driverId': driverId,
        'amount': fare,
        'currency': currency,
        'method': method,
        'status': paymentStatus,
        'provider': provider,
        'providerRef': null, // later: gateway reference
        'errorMessage': null,
        'createdAt': now,
        'updatedAt': now,
        'paidAt': now,
      }, SetOptions(merge: true));

      // 3) Ensure wallet exists and update it
      final walletRef = _fs.collection('wallets').doc(driverId);
      final walletSnap = await tx.get(walletRef);

      double balance = 0;
      double lifetime = 0;

      if (walletSnap.exists) {
        final w = walletSnap.data() as Map<String, dynamic>;
        balance = ((w['balance'] as num?) ?? 0).toDouble();
        lifetime = ((w['lifetimeEarnings'] as num?) ?? 0).toDouble();
      }

      final newBalance = balance + driverEarnings;
      final newLifetime = lifetime + driverEarnings;

      tx.set(walletRef, {
        'driverId': driverId,
        'currency': currency,
        'balance': newBalance,
        'lifetimeEarnings': newLifetime,
        'updatedAt': now,
      }, SetOptions(merge: true));

      // 4) Write wallet transaction rows
      final txRef = walletRef.collection('transactions').doc(); // auto id
      tx.set(txRef, {
        'rideId': rideId,
        'type': 'earning',
        'amount': driverEarnings,
        'currency': currency,
        'createdAt': now,
        'meta': {'method': method, 'platformCommission': platformCommission},
      });

      // Optional: platform ledger record (if you want)
      // tx.set(_fs.collection('platformTransactions').doc(), {...})
    });
  }
}
