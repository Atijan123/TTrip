// (FULL FILE) — sets paymentStatus at completion + shows Payment actions section
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'driver_earnings_screen.dart';
import 'rate_rider_dialog.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen> {
  final _auth = FirebaseAuth.instance;
  final _firestore = FirebaseFirestore.instance;

  final MapController _mapController = MapController();

  bool _online = false;
  bool _updatingLocation = false;
  String? _error;

  double _lat = 13.4531;
  double _lng = -16.5775;

  late TextEditingController _latCtrl;
  late TextEditingController _lngCtrl;

  final Set<String> _activeServiceTypes = {'car'};

  final List<Map<String, String>> _services = const [
    {'key': 'car', 'label': 'Car'},
    {'key': 'bike', 'label': 'Bike'},
    {'key': 'tuktuk', 'label': 'TukTuk'},
    {'key': 'xl', 'label': 'XL'},
    {'key': 'delivery', 'label': 'Delivery'},
  ];

  @override
  void initState() {
    super.initState();
    _latCtrl = TextEditingController(text: _lat.toStringAsFixed(6));
    _lngCtrl = TextEditingController(text: _lng.toStringAsFixed(6));
    _loadInitialDriverDoc();
  }

  @override
  void dispose() {
    _latCtrl.dispose();
    _lngCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitialDriverDoc() async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      final doc =
          await _firestore.collection('driverLocations').doc(user.uid).get();

      if (doc.exists) {
        final data = doc.data()!;
        final isOnline = (data['isOnline'] as bool?) ?? false;
        final loc = data['location'] as Map<String, dynamic>?;

        final serviceTypes =
            (data['serviceTypes'] as List?)?.cast<String>() ?? ['car'];

        if (loc != null) {
          final dLat = (loc['lat'] as num?)?.toDouble() ?? _lat;
          final dLng = (loc['lng'] as num?)?.toDouble() ?? _lng;
          _lat = dLat;
          _lng = dLng;
          _latCtrl.text = dLat.toStringAsFixed(6);
          _lngCtrl.text = dLng.toStringAsFixed(6);
        }

        setState(() {
          _online = isOnline;
          _activeServiceTypes
            ..clear()
            ..addAll(serviceTypes);
        });
      } else {
        await _firestore.collection('driverLocations').doc(user.uid).set({
          'isOnline': false,
          'isBusy': false,
          'serviceTypes': _activeServiceTypes.toList(),
          'location': {'lat': _lat, 'lng': _lng},
          'activeRideId': null,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      setState(() => _error = 'Error loading driver profile: $e');
    }
  }

  Future<void> _setOnline(bool value) async {
    final user = _auth.currentUser;
    if (user == null) return;

    setState(() {
      _online = value;
      _error = null;
    });

    try {
      await _firestore.collection('driverLocations').doc(user.uid).set({
        'isOnline': value,
        if (!value) 'isBusy': false,
        if (!value) 'activeRideId': null,
        'serviceTypes': _activeServiceTypes.toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      setState(() => _error = 'Error updating online status: $e');
    }
  }

  Future<void> _updateServiceTypesOnBackend() async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      await _firestore.collection('driverLocations').doc(user.uid).set({
        'serviceTypes': _activeServiceTypes.toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      setState(() => _error = 'Error updating service types: $e');
    }
  }

  Future<void> _updateLocation() async {
    final user = _auth.currentUser;
    if (user == null) return;

    setState(() {
      _updatingLocation = true;
      _error = null;
    });

    try {
      final lat = double.tryParse(_latCtrl.text) ?? _lat;
      final lng = double.tryParse(_lngCtrl.text) ?? _lng;

      _lat = lat;
      _lng = lng;

      await _firestore.collection('driverLocations').doc(user.uid).set({
        'location': {'lat': lat, 'lng': lng},
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      _mapController.move(LatLng(lat, lng), 14);
    } catch (e) {
      setState(() => _error = 'Error updating location: $e');
    } finally {
      if (mounted) setState(() => _updatingLocation = false);
    }
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _activeRideStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    return _firestore
        .collection('rides')
        .where('driverId', isEqualTo: user.uid)
        .where(
          'status',
          whereIn: [
            'accepted',
            'on_the_way',
            'arrived',
            'started',
          ],
        )
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _openRequestsStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();
    if (_activeServiceTypes.isEmpty) return const Stream.empty();

    return _firestore
        .collection('rides')
        .where('status', isEqualTo: 'requested')
        .where('driverId', isNull: true)
        .where('serviceType', whereIn: _activeServiceTypes.toList())
        .limit(20)
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _pendingPaymentsStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    return _firestore
        .collection('rides')
        .where('driverId', isEqualTo: user.uid)
        .where('status', isEqualTo: 'completed')
        .where(
          'paymentStatus',
          whereIn: ['requires_cash', 'pending_confirmation'],
        )
        .snapshots();
  }

  Future<void> _acceptRide(
    DocumentSnapshot<Map<String, dynamic>> rideSnap,
  ) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final rideRef = rideSnap.reference;
    final driverLocRef = _firestore.collection('driverLocations').doc(user.uid);

    try {
      await _firestore.runTransaction((tx) async {
        final latest = await tx.get(rideRef);
        if (!latest.exists) return;
        final data = latest.data() as Map<String, dynamic>;
        final status = (data['status'] ?? 'requested') as String;
        if (status != 'requested') return;
        if (data['driverId'] != null) return;

        tx.update(rideRef, {
          'status': 'accepted',
          'driverId': user.uid,
          'updatedAt': FieldValue.serverTimestamp(),
        });

        tx.set(driverLocRef, {
          'isBusy': true,
          'activeRideId': rideRef.id,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } catch (e) {
      setState(() => _error = 'Error accepting ride: $e');
    }
  }

  Future<void> _rejectRide(
    DocumentSnapshot<Map<String, dynamic>> rideSnap,
  ) async {
    // v1 dispatch: do not write "rejected" server state; just ignore/dismiss locally.
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Request dismissed.')),
    );
  }

  Future<void> _updateRideStatus(
    DocumentSnapshot<Map<String, dynamic>> rideSnap,
    String newStatus, {
    bool freeDriver = false,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final rideRef = rideSnap.reference;
    final driverLocRef = _firestore.collection('driverLocations').doc(user.uid);

    try {
      final batch = _firestore.batch();
      final data = rideSnap.data() ?? {};

      final rideUpdate = <String, dynamic>{
        'status': newStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (newStatus == 'completed') {
        final paymentMethod = (data['paymentMethod'] ?? 'cash') as String;
        final fareNum = (data['estimatedFare'] as num?) ?? 0;
        final fare = fareNum.toDouble();

        final driverEarnings = fare * 0.8;
        final platformCommission = fare * 0.2;

        final paymentStatus =
            paymentMethod == 'cash' ? 'requires_cash' : 'requires_payment';

        rideUpdate.addAll({
          'paymentStatus': paymentStatus,
          'driverEarnings': driverEarnings,
          'platformCommission': platformCommission,
          'completedAt': FieldValue.serverTimestamp(),
        });
      }

      batch.update(rideRef, rideUpdate);

      if (freeDriver) {
        batch.set(driverLocRef, {
          'isBusy': false,
          'activeRideId': null,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await batch.commit();

      if (newStatus == 'completed' && mounted) {
        final riderId = (data['riderId'] as String?) ?? '';
        final alreadyRated = (data['driverRating'] as num?) != null;

        if (riderId.isNotEmpty && !alreadyRated) {
          // ignore: use_build_context_synchronously
          showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder:
                (_) => RateRiderDialog(
                  rideId: rideRef.id,
                  riderId: riderId,
                  driverId: user.uid,
                ),
          );
        }
      }
    } catch (e) {
      setState(() => _error = 'Error updating ride: $e');
    }
  }

  Future<void> _markCashCollected(
    DocumentSnapshot<Map<String, dynamic>> rideSnap,
  ) async {
    try {
      await rideSnap.reference.set({
        'paymentStatus': 'cash_collected',
        'cashCollectedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cash marked as collected')),
        );
      }
    } catch (e) {
      setState(() => _error = 'Failed to mark cash collected: $e');
    }
  }

  Future<void> _confirmRiderPayment(
    DocumentSnapshot<Map<String, dynamic>> rideSnap,
  ) async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      final fs = FirebaseFirestore.instance;
      final rideRef = rideSnap.reference;

      final paymentQuery =
          await fs
              .collection('payments')
              .where('rideId', isEqualTo: rideRef.id)
              .where('driverId', isEqualTo: user.uid)
              .limit(1)
              .get();

      final batch = fs.batch();

      batch.set(rideRef, {
        'paymentStatus': 'paid',
        'paidAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (paymentQuery.docs.isNotEmpty) {
        batch.set(paymentQuery.docs.first.reference, {
          'status': 'paid',
          'confirmedByDriverAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await batch.commit();

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Payment confirmed')));
      }
    } catch (e) {
      setState(() => _error = 'Failed to confirm payment: $e');
    }
  }

  Widget _buildMap() {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(initialCenter: LatLng(_lat, _lng), initialZoom: 14),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.driver_app',
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: LatLng(_lat, _lng),
              width: 40,
              height: 40,
              child: const Icon(
                Icons.directions_car_filled,
                color: _brandCharcoal,
                size: 32,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRideCardBase({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _brandCharcoal,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _buildPendingPaymentCard(
    DocumentSnapshot<Map<String, dynamic>> rideSnap,
  ) {
    final data = rideSnap.data() ?? {};
    final fare = (data['estimatedFare'] as num?)?.toDouble() ?? 0.0;
    final paymentMethod = (data['paymentMethod'] ?? 'cash') as String;
    final paymentStatus = (data['paymentStatus'] ?? 'pending') as String;
    final rideId = rideSnap.id;
    final ref = (data['paymentReference'] as String?) ?? '';

    if (paymentStatus == 'requires_cash') {
      return _buildRideCardBase(
        title: 'Cash collection',
        subtitle:
            'Ride ${rideId.substring(0, 6)} • D ${fare.toStringAsFixed(0)}',
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton(
                onPressed: () => _markCashCollected(rideSnap),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _brandPink,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('Mark cash collected'),
              ),
            ),
          ],
        ),
      );
    }

    return _buildRideCardBase(
      title: 'Payment pending confirmation',
      subtitle:
          'Ride ${rideId.substring(0, 6)} • D ${fare.toStringAsFixed(0)} • ${paymentMethod.replaceAll('_', ' ')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ref.isNotEmpty)
            Text(
              'Reference: $ref',
              style: const TextStyle(fontSize: 12, color: _brandCharcoal),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed:
                      () => setState(() => _error = 'Add dispute flow later.'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _brandCharcoal,
                    side: BorderSide(color: Colors.grey.shade300),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Report issue'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _confirmRiderPayment(rideSnap),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _brandPink,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Confirm paid'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActiveRideCard(DocumentSnapshot<Map<String, dynamic>> rideSnap) {
    final data = rideSnap.data()!;
    final status = (data['status'] ?? 'requested') as String;
    final pickup = (data['pickupLocation']?['address'] ?? 'Pickup') as String;
    final dropoff =
        (data['dropoffLocation']?['address'] ?? 'Destination') as String;
    final fare = (data['estimatedFare'] as num?)?.toDouble();
    final serviceType = (data['serviceType'] ?? '') as String;

    String headline;
    String sub;
    String primaryLabel = '';
    String? secondaryLabel;
    VoidCallback? onPrimary;
    VoidCallback? onSecondary;

    switch (status) {
      case 'requested':
        headline = 'New TTRIP request';
        sub = 'Tap accept to pick up this rider.';
        primaryLabel = 'Accept';
        secondaryLabel = 'Reject';
        onPrimary = () => _acceptRide(rideSnap);
        onSecondary = () => _rejectRide(rideSnap);
        break;
      case 'accepted':
        headline = 'Head to pickup';
        sub = 'Drive towards the rider pickup point.';
        primaryLabel = 'On the way';
        onPrimary = () => _updateRideStatus(rideSnap, 'on_the_way');
        break;
      case 'on_the_way':
        headline = 'On the way';
        sub = 'Mark “Arrived” when you reach the rider.';
        primaryLabel = 'Arrived at pickup';
        onPrimary = () => _updateRideStatus(rideSnap, 'arrived');
        break;
      case 'arrived':
        headline = 'Waiting for rider';
        sub = 'Start the trip when the rider is onboard.';
        primaryLabel = 'Start trip';
        onPrimary = () => _updateRideStatus(rideSnap, 'started');
        break;
      case 'started':
        headline = 'Trip in progress';
        sub = 'Complete the trip when you drop off the rider.';
        primaryLabel = 'Complete trip';
        onPrimary =
            () => _updateRideStatus(rideSnap, 'completed', freeDriver: true);
        break;
      default:
        headline = 'Trip';
        sub = status;
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _brandPink.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.local_taxi, size: 16, color: _brandPink),
                    const SizedBox(width: 4),
                    Text(
                      serviceType.isEmpty ? 'TTRIP' : serviceType.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _brandPink,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                status.toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  letterSpacing: 0.3,
                  fontWeight: FontWeight.w600,
                  color: _brandCharcoal,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            headline,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: _brandCharcoal,
            ),
          ),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: _brandPink,
                    ),
                  ),
                  Container(width: 2, height: 22, color: Colors.grey[300]),
                  const Icon(Icons.flag, size: 16, color: _brandCharcoal),
                ],
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pickup,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      dropoff,
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (fare != null) ...[
            const SizedBox(height: 8),
            Text(
              'Fare • D ${fare.toStringAsFixed(0)}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _brandCharcoal,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (secondaryLabel != null) ...[
                Expanded(
                  child: TextButton(
                    onPressed: onSecondary,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.grey[800],
                    ),
                    child: Text(secondaryLabel),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (primaryLabel.isNotEmpty)
                Expanded(
                  child: ElevatedButton(
                    onPressed: onPrimary,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _brandPink,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      primaryLabel,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(100),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.03),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.local_taxi,
                              size: 18,
                              color: _brandPink,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'TTRIP Driver',
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: _brandCharcoal,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Earnings',
                        icon: const Icon(
                          Icons.account_balance_wallet_outlined,
                          color: _brandCharcoal,
                        ),
                        onPressed:
                            () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const DriverEarningsScreen(),
                              ),
                            ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: _online ? Colors.green : Colors.grey,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _online ? 'Online' : 'Offline',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: _brandCharcoal,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Switch(
                              value: _online,
                              onChanged: _setOnline,
                              activeColor: Colors.white,
                              activeTrackColor: Colors.green,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Container(color: Colors.white, child: _buildMap()),
                    ),
                  ),
                ),
                const SizedBox(height: 90),
              ],
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: double.infinity,
                  constraints: BoxConstraints(
                    maxHeight: media.size.height * 0.65,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x1F000000),
                        blurRadius: 18,
                        offset: Offset(0, -4),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      10,
                      16,
                      8 + media.padding.bottom,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: Colors.grey[300],
                              borderRadius: BorderRadius.circular(100),
                            ),
                          ),
                        ),
                        Text(
                          _online
                              ? 'You are ONLINE and visible to riders'
                              : 'You are OFFLINE. Go online to receive TTRIPs.',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: _brandCharcoal,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Service type',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _brandCharcoal,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children:
                              _services.map((svc) {
                                final key = svc['key']!;
                                final label = svc['label']!;
                                final selected = _activeServiceTypes.contains(
                                  key,
                                );
                                return ChoiceChip(
                                  label: Text(label),
                                  selected: selected,
                                  selectedColor: _brandPink,
                                  labelStyle: TextStyle(
                                    color:
                                        selected
                                            ? Colors.white
                                            : _brandCharcoal,
                                    fontWeight:
                                        selected
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                  ),
                                  onSelected: (_) {
                                    setState(() {
                                      if (selected &&
                                          _activeServiceTypes.length == 1) {
                                        return;
                                      }
                                      if (selected) {
                                        _activeServiceTypes.remove(key);
                                      } else {
                                        _activeServiceTypes.add(key);
                                      }
                                    });
                                    _updateServiceTypesOnBackend();
                                  },
                                );
                              }).toList(),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Simulated location',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _brandCharcoal,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _latCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Latitude',
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _lngCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Longitude',
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: ElevatedButton(
                            onPressed:
                                _updatingLocation ? null : _updateLocation,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _brandPink,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child:
                                _updatingLocation
                                    ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor: AlwaysStoppedAnimation(
                                          Colors.white,
                                        ),
                                      ),
                                    )
                                    : const Text('Update location'),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            _error!,
                            style: const TextStyle(
                              color: Colors.red,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: _activeRideStream(),
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 8.0),
                                child: Text(
                                  'Error loading rides: ${snapshot.error}',
                                  style: const TextStyle(
                                    color: Colors.red,
                                    fontSize: 12,
                                  ),
                                ),
                              );
                            }
                            if (snapshot.hasData &&
                                snapshot.data!.docs.isNotEmpty) {
                              return _buildActiveRideCard(
                                snapshot.data!.docs.first,
                              );
                            }

                            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                              stream: _openRequestsStream(),
                              builder: (context, rsnap) {
                                if (rsnap.hasError) {
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 8.0),
                                    child: Text(
                                      'Error loading requests: ${rsnap.error}',
                                      style: const TextStyle(
                                        color: Colors.red,
                                        fontSize: 12,
                                      ),
                                    ),
                                  );
                                }
                                if (!rsnap.hasData || rsnap.data!.docs.isEmpty) {
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 16.0),
                                    child: Text(
                                      'No active trip right now.\nGo online and wait for a request.',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: Colors.grey[700],
                                      ),
                                    ),
                                  );
                                }
                                return _buildActiveRideCard(rsnap.data!.docs.first);
                              },
                            );
                          },
                        ),
                        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: _pendingPaymentsStream(),
                          builder: (context, snapshot) {
                            if (!snapshot.hasData ||
                                snapshot.data!.docs.isEmpty) {
                              return const SizedBox.shrink();
                            }
                            final docs = snapshot.data!.docs;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 14),
                                Text(
                                  'Payment actions',
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: _brandCharcoal,
                                  ),
                                ),
                                ...docs.map(_buildPendingPaymentCard),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
