// (FULL FILE) — includes Pay Now + payment status display
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:rider_app/rider/rider_history_screen.dart';
import 'package:rider_app/payments/payment_instructions_screen.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

class RiderHomeScreen extends StatefulWidget {
  const RiderHomeScreen({super.key});

  @override
  State<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends State<RiderHomeScreen> {
  bool _loading = false;
  String? _lastRideId;
  String? _error;
  double? _lastDriverDistanceKm;

  // --- Rating state (for completed trip) ---
  double _selectedRating = 0;
  bool _submittingRating = false;
  String? _ratingError;

  String _pickup = 'Use current location';
  String _dropoff = '';
  String _selectedService = 'Car';
  double _estimatedFare = 250;

  // Payment method
  String _selectedPaymentMethod = 'cash';

  final List<Map<String, String>> _paymentMethods = const [
    {'key': 'cash', 'label': 'Cash'},
    {'key': 'mobile_money', 'label': 'Mobile money'},
    {'key': 'card', 'label': 'Card'},
  ];

  // For now we use static pickup around Banjul
  final double _pickupLat = 13.4531;
  final double _pickupLng = -16.5775;

  String? _currentDriverId;

  // Map
  final MapController _mapController = MapController();
  final double _mapZoom = 14;

  final List<String> _services = ['Car', 'Bike', 'TukTuk', 'XL', 'Delivery'];

  Future<void> _submitDriverRating(
    DocumentSnapshot<Map<String, dynamic>> rideSnap,
    double rating,
  ) async {
    if (rating <= 0) return;

    setState(() {
      _submittingRating = true;
      _ratingError = null;
    });

    try {
      await rideSnap.reference.update({
        'riderRating': rating,
        'riderRatedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        setState(() {
          _selectedRating = 0;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _ratingError = 'Error submitting rating: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _submittingRating = false;
        });
      }
    }
  }

  // ---------- RIDE CREATION ----------

  Future<void> _createRide() async {
    if (_dropoff.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your destination')),
      );
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _lastRideId = null;
      _currentDriverId = null;
      _lastDriverDistanceKm = null;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('Not signed in');

      final firestore = FirebaseFirestore.instance;
      final serviceKey = _selectedService.toLowerCase();

      final driversSnap =
          await firestore
              .collection('driverLocations')
              .where('serviceTypes', arrayContains: serviceKey)
              .get();

      String? chosenDriverId;
      double? chosenDistanceKm;

      if (driversSnap.docs.isNotEmpty) {
        double bestDistance = double.infinity;

        for (final doc in driversSnap.docs) {
          final data = doc.data();

          final isOnline = (data['isOnline'] as bool?) ?? false;
          final isBusy = (data['isBusy'] as bool?) ?? false;

          if (!isOnline || isBusy) continue;

          final loc = data['location'] as Map<String, dynamic>?;
          if (loc == null) continue;

          final dLat = (loc['lat'] as num?)?.toDouble();
          final dLng = (loc['lng'] as num?)?.toDouble();
          if (dLat == null || dLng == null) continue;

          final distance = Distance().as(
            LengthUnit.Kilometer,
            LatLng(_pickupLat, _pickupLng),
            LatLng(dLat, dLng),
          );

          if (distance < bestDistance) {
            bestDistance = distance;
            chosenDriverId = doc.id;
            chosenDistanceKm = distance;
          }
        }
      }

      final rides = firestore.collection('rides');

      final docRef = await rides.add({
        'riderId': user.uid,
        'driverId': null, // v1 dispatch: driver claims the ride
        'serviceType': serviceKey,
        'status': chosenDriverId == null ? 'no_driver' : 'requested',
        'pickupLocation': {
          'lat': _pickupLat,
          'lng': _pickupLng,
          'address': _pickup,
        },
        'dropoffLocation': {
          'lat': 13.4560,
          'lng': -16.5780,
          'address': _dropoff,
        },
        'estimatedFare': _estimatedFare,
        'paymentMethod': _selectedPaymentMethod,
        'paymentStatus': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      setState(() {
        _lastRideId = docRef.id;
        _currentDriverId = null;
        _lastDriverDistanceKm = chosenDistanceKm;
      });

      if (chosenDriverId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No drivers online for this service right now.'),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Ride requested! Driver assigned: ${chosenDriverId.substring(0, 6)}…',
            ),
          ),
        );
      }
    } catch (e) {
      setState(() {
        _error = 'Error creating ride: $e';
      });
    } finally {
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _cancelRide(String rideId, String? driverId) async {
    setState(() {
      _error = null;
    });

    try {
      final firestore = FirebaseFirestore.instance;
      final rideRef = firestore.collection('rides').doc(rideId);
      await rideRef.update({
        'status': 'cancelled_by_rider',
        'updatedAt': FieldValue.serverTimestamp(),
      });

      setState(() {
        _currentDriverId = null;
        _lastDriverDistanceKm = null;
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Ride cancelled')));
    } catch (e) {
      setState(() {
        _error = 'Error cancelling ride: $e';
      });
    }
  }

  // ---------- STATUS + DRIVER CARD ----------

  Widget _buildCurrentRideStatus() {
    if (_lastRideId == null) return const SizedBox.shrink();

    final rideDoc = FirebaseFirestore.instance
        .collection('rides')
        .doc(_lastRideId);

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: rideDoc.snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        if (snapshot.hasError) {
          return Text(
            'Error loading ride: ${snapshot.error}',
            style: const TextStyle(color: Colors.red, fontSize: 12),
          );
        }

        final data = snapshot.data!.data();
        if (data == null) return const SizedBox.shrink();

        final status = (data['status'] ?? 'requested') as String;
        final driverId = data['driverId'] as String?;
        final serviceType = (data['serviceType'] ?? '') as String;

        if (driverId != _currentDriverId) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            setState(() => _currentDriverId = driverId);
          });
        }

        final riderRating = (data['riderRating'] as num?)?.toDouble();
        final paymentMethod = (data['paymentMethod'] ?? 'cash') as String;
        final paymentStatus = (data['paymentStatus'] ?? 'pending') as String;

        String prettyStatus;
        switch (status) {
          case 'requested':
            prettyStatus = 'Waiting for driver to accept…';
            break;
          case 'accepted':
            prettyStatus = 'Driver accepted your TTRIP';
            break;
          case 'on_the_way':
            prettyStatus = 'Driver is on the way';
            break;
          case 'arrived':
            prettyStatus = 'Driver has arrived at pickup';
            break;
          case 'started':
            prettyStatus = 'Trip in progress';
            break;
          case 'completed':
            prettyStatus = 'Trip completed';
            break;
          case 'no_driver':
            prettyStatus = 'No driver available';
            break;
          case 'cancelled_by_rider':
            prettyStatus = 'You cancelled this trip';
            break;
          default:
            prettyStatus = status;
        }

        final canCancel = [
          'requested',
          'accepted',
          'on_the_way',
          'arrived',
        ].contains(status);

        final isFinished = [
          'completed',
          'cancelled_by_rider',
          'no_driver',
        ].contains(status);

        final needsPayment =
            status == 'completed' &&
            paymentMethod != 'cash' &&
            paymentStatus == 'requires_payment';
        final awaitingConfirmation =
            status == 'completed' &&
            paymentMethod != 'cash' &&
            paymentStatus == 'pending_confirmation';
        final paid =
            paymentStatus == 'paid' || paymentStatus == 'cash_collected';

        return Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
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
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _brandPink.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.directions_car,
                          size: 14,
                          color: _brandPink,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          serviceType.isEmpty
                              ? 'TTRIP'
                              : serviceType.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _brandPink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'My trips',
                    icon: const Icon(Icons.history),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const RiderHistoryScreen(),
                        ),
                      );
                    },
                  ),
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
                prettyStatus,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: _brandCharcoal,
                ),
              ),
              if (driverId != null) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    const CircleAvatar(
                      radius: 14,
                      backgroundColor: _brandCharcoal,
                      child: Icon(Icons.person, size: 16, color: Colors.white),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Driver • ${driverId.substring(0, 6)}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ],

              // PAYMENT UI (manual)
              if (status == 'completed' && paymentMethod != 'cash') ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(
                      Icons.payments_outlined,
                      color: _brandCharcoal,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Payment • ${paymentMethod.replaceAll('_', ' ')}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _brandCharcoal,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color:
                            paid
                                ? Colors.green.withOpacity(0.10)
                                : _brandPink.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        paid
                            ? 'PAID'
                            : awaitingConfirmation
                            ? 'PENDING CONFIRM'
                            : needsPayment
                            ? 'PAY NOW'
                            : paymentStatus.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: paid ? Colors.green[700] : _brandPink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (needsPayment && driverId != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _brandPink,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        final fareNum = (data['estimatedFare'] as num?) ?? 0;
                        final fare = fareNum.toDouble();

                        await Navigator.of(context).push<bool>(
                          MaterialPageRoute(
                            builder:
                                (_) => PaymentInstructionsScreen(
                                  rideId: snapshot.data!.id,
                                  driverId: driverId,
                                  amountDalasi: fare,
                                  paymentMethod: paymentMethod,
                                ),
                          ),
                        );
                      },
                      child: const Text('Pay now'),
                    ),
                  ),
                ],
                if (awaitingConfirmation) ...[
                  Text(
                    'You marked payment as paid. Waiting for the driver to confirm.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ],
              ],

              // Rating section
              if (status == 'completed') ...[
                const SizedBox(height: 12),
                if (riderRating == null) ...[
                  const Text(
                    'Rate your driver',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: _brandCharcoal,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: List.generate(5, (index) {
                      final starIndex = index + 1;
                      final isFilled = _selectedRating >= starIndex;
                      return IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: Icon(
                          isFilled
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          color: isFilled ? Colors.amber : Colors.grey,
                          size: 28,
                        ),
                        onPressed: () {
                          setState(() {
                            _selectedRating = starIndex.toDouble();
                          });
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 4),
                  if (_ratingError != null)
                    Text(
                      _ratingError!,
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed:
                          (_selectedRating > 0 && !_submittingRating)
                              ? () => _submitDriverRating(
                                snapshot.data!,
                                _selectedRating,
                              )
                              : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _brandPink,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child:
                          _submittingRating
                              ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                              : const Text(
                                'Submit rating',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                    ),
                  ),
                ] else ...[
                  Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        color: Colors.amber,
                        size: 22,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'You rated this trip ${riderRating.toStringAsFixed(1)} ★',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: _brandCharcoal,
                        ),
                      ),
                    ],
                  ),
                ],
              ],

              _buildDriverEtaRow(),

              if (canCancel) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => _cancelRide(_lastRideId!, driverId),
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    child: const Text('Cancel trip'),
                  ),
                ),
              ],

               if (isFinished) ...[
                const Divider(),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () {
                      setState(() {
                        _lastRideId = null;
                        _currentDriverId = null;
                        _lastDriverDistanceKm = null;
                      });
                    },
                    child: const Text('Clear card'),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _selectService(String service) {
    setState(() {
      _selectedService = service;
      switch (service) {
        case 'Bike':
          _estimatedFare = 150;
          break;
        case 'TukTuk':
          _estimatedFare = 180;
          break;
        case 'XL':
          _estimatedFare = 350;
          break;
        case 'Delivery':
          _estimatedFare = 200;
          break;
        default:
          _estimatedFare = 250;
      }
    });
  }

  Widget _buildDriverEtaRow() {
    if (_currentDriverId == null || _lastDriverDistanceKm == null) {
      return const SizedBox.shrink();
    }

    final km = _lastDriverDistanceKm!;
    final etaMinutes = (km * 2.4).clamp(1, 60).round();

    return Padding(
      padding: const EdgeInsets.only(top: 6.0),
      child: Text(
        'Driver is approx ${km.toStringAsFixed(1)} km away (~$etaMinutes min)',
        style: const TextStyle(fontSize: 12, color: Colors.grey),
      ),
    );
  }

  Widget _buildMap(BuildContext context) {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: LatLng(_pickupLat, _pickupLng),
        initialZoom: _mapZoom,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.rider_app',
        ),
        _buildMarkersLayer(),
      ],
    );
  }

  Widget _buildMarkersLayer() {
    final baseMarkers = <Marker>[
      Marker(
        point: LatLng(_pickupLat, _pickupLng),
        width: 40,
        height: 40,
        child: const Icon(Icons.location_pin, color: _brandPink, size: 36),
      ),
    ];

    if (_currentDriverId == null) {
      return MarkerLayer(markers: baseMarkers);
    }

    final driverDoc = FirebaseFirestore.instance
        .collection('driverLocations')
        .doc(_currentDriverId);

    return StreamBuilder<DocumentSnapshot>(
      stream: driverDoc.snapshots(),
      builder: (context, snapshot) {
        final markers = List<Marker>.from(baseMarkers);

        if (snapshot.hasData && snapshot.data!.exists) {
          final data = snapshot.data!.data() as Map<String, dynamic>?;
          final loc = data?['location'] as Map<String, dynamic>?;

          final dLat = (loc?['lat'] as num?)?.toDouble();
          final dLng = (loc?['lng'] as num?)?.toDouble();

          if (dLat != null && dLng != null) {
            final driverPoint = LatLng(dLat, dLng);

            markers.add(
              Marker(
                point: driverPoint,
                width: 36,
                height: 36,
                child: const Icon(
                  Icons.directions_car_filled,
                  color: _brandCharcoal,
                  size: 30,
                ),
              ),
            );

            final center = LatLng(
              (_pickupLat + dLat) / 2,
              (_pickupLng + dLng) / 2,
            );
            _mapController.move(center, _mapZoom);

            final distanceKm = Distance().as(
              LengthUnit.Kilometer,
              LatLng(_pickupLat, _pickupLng),
              driverPoint,
            );

            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                _lastDriverDistanceKm = distanceKm;
              });
            });
          }
        }

        return MarkerLayer(markers: markers);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                              'TTRIP',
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
                        tooltip: 'My trips',
                        icon: const Icon(
                          Icons.history,
                          size: 20,
                          color: _brandCharcoal,
                        ),
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const RiderHistoryScreen(),
                            ),
                          );
                        },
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
                        child: const Row(
                          children: [
                            Icon(
                              Icons.person_pin_circle_outlined,
                              size: 16,
                              color: _brandCharcoal,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Rider',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: _brandCharcoal,
                              ),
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
                      child: Container(
                        color: Colors.white,
                        child: _buildMap(context),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 72),
              ],
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: _buildBottomSheet(context, media),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSheet(BuildContext context, MediaQueryData media) {
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(maxHeight: media.size.height * 0.6),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Color(0x1F000000),
              blurRadius: 18,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 8 + media.padding.bottom),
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
                'Where are you going?',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: _brandCharcoal,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F4F6),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: _brandPink,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            initialValue: _pickup,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Pickup (e.g. Kairaba Avenue)',
                              border: InputBorder.none,
                            ),
                            onChanged: (v) => setState(() => _pickup = v),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 14),
                    Row(
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: _brandCharcoal,
                          ),
                          child: const Icon(
                            Icons.arrow_downward,
                            size: 12,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            initialValue: _dropoff,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Dropoff (your destination)',
                              border: InputBorder.none,
                            ),
                            onChanged: (v) => setState(() => _dropoff = v),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Choose your TTRIP',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: _brandCharcoal,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children:
                    _services
                        .map(
                          (service) => ChoiceChip(
                            label: Text(service),
                            selected: service == _selectedService,
                            selectedColor: _brandPink,
                            labelStyle: TextStyle(
                              color:
                                  service == _selectedService
                                      ? Colors.white
                                      : _brandCharcoal,
                              fontWeight:
                                  service == _selectedService
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                            ),
                            onSelected: (_) => _selectService(service),
                          ),
                        )
                        .toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 12),
                        Text(
                          'Payment method',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _brandCharcoal,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children:
                              _paymentMethods.map((pm) {
                                final key = pm['key']!;
                                final label = pm['label']!;
                                final selected = _selectedPaymentMethod == key;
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
                                  onSelected:
                                      (_) => setState(
                                        () => _selectedPaymentMethod = key,
                                      ),
                                );
                              }).toList(),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Est. fare',
                          style: textTheme.bodySmall?.copyWith(
                            color: Colors.grey[600],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'D ${_estimatedFare.toStringAsFixed(0)}',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: _brandCharcoal,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _createRide,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brandPink,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child:
                            _loading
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
                                : const Text(
                                  'Confirm TTRIP',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_error != null) ...[
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.red, fontSize: 12),
                ),
                const SizedBox(height: 4),
              ],
              _buildCurrentRideStatus(),
            ],
          ),
        ),
      ),
    );
  }
}
