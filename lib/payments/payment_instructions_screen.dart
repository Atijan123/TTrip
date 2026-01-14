import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

const _brandPink = Color(0xFFFF4C69);
const _brandCharcoal = Color(0xFF1E1F26);

/// Manual payment instructions (Wave / QMoney / Card placeholder).
///
/// Flow:
/// 1) Rider opens this screen when a ride is completed and paymentStatus == 'requires_payment'
/// 2) Rider selects provider + enters payer phone (optional) + taps "I've paid"
/// 3) App writes/updates:
///    - rides/{rideId}.paymentStatus = 'pending_confirmation'
///    - payments/{autoId} (upsert by rideId+riderId)
///
/// Then the driver can confirm payment from the driver app.
class PaymentInstructionsScreen extends StatefulWidget {
  final String rideId;
  final String driverId;
  final double amountDalasi;
  final String
  paymentMethod; // 'mobile_money' | 'card' (cash shouldn't come here)

  const PaymentInstructionsScreen({
    super.key,
    required this.rideId,
    required this.driverId,
    required this.amountDalasi,
    required this.paymentMethod,
  });

  @override
  State<PaymentInstructionsScreen> createState() =>
      _PaymentInstructionsScreenState();
}

class _PaymentInstructionsScreenState extends State<PaymentInstructionsScreen> {
  bool _submitting = false;
  String? _error;

  String _provider = 'wave'; // wave | qmoney | card
  final _payerPhoneCtrl = TextEditingController();
  final _referenceCtrl = TextEditingController();

  // TODO: Replace with your real business wallet numbers later (Wave / QMoney).
  static const String _wavePayTo = '+220 XXX XXXX';
  static const String _qmoneyPayTo = '+220 XXX XXXX';

  @override
  void initState() {
    super.initState();
    _referenceCtrl.text = _buildReference(widget.rideId);
    if (widget.paymentMethod == 'card') _provider = 'card';
  }

  @override
  void dispose() {
    _payerPhoneCtrl.dispose();
    _referenceCtrl.dispose();
    super.dispose();
  }

  String _buildReference(String rideId) {
    final shortId = rideId.length >= 8 ? rideId.substring(0, 8) : rideId;
    return 'TTRIP-$shortId';
  }

  Future<void> _markAsPaid() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() => _error = 'Not signed in.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final fs = FirebaseFirestore.instance;
      final rideRef = fs.collection('rides').doc(widget.rideId);

      // Create a payment doc (upsert by rideId+riderId for simplicity)
      final paymentQuery =
          await fs
              .collection('payments')
              .where('rideId', isEqualTo: widget.rideId)
              .where('riderId', isEqualTo: user.uid)
              .limit(1)
              .get();

      final payRef =
          paymentQuery.docs.isNotEmpty
              ? paymentQuery.docs.first.reference
              : fs.collection('payments').doc();

      final batch = fs.batch();

      batch.set(payRef, {
        'paymentId': payRef.id,
        'rideId': widget.rideId,
        'riderId': user.uid,
        'driverId': widget.driverId,
        'amountDalasi': widget.amountDalasi,
        'method': widget.paymentMethod, // mobile_money | card
        'provider': _provider, // wave | qmoney | card
        'payerPhone':
            _payerPhoneCtrl.text.trim().isEmpty
                ? null
                : _payerPhoneCtrl.text.trim(),
        'reference': _referenceCtrl.text.trim(),
        'status': 'pending_confirmation',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      batch.set(rideRef, {
        'paymentStatus': 'pending_confirmation',
        'paymentProvider': _provider,
        'paymentReference': _referenceCtrl.text.trim(),
        'paymentMarkedPaidAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await batch.commit();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Marked as paid. Waiting for driver confirmation.'),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Payment update failed: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _providerTile({
    required String keyName,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final selected = _provider == keyName;
    return InkWell(
      onTap: _submitting ? null : () => setState(() => _provider = keyName),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? _brandPink : Colors.grey.shade300,
          ),
          color: selected ? _brandPink.withOpacity(0.08) : Colors.white,
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? _brandPink : _brandCharcoal),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _brandCharcoal,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ],
              ),
            ),
            if (selected) const Icon(Icons.check_circle, color: _brandPink),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final amount = widget.amountDalasi;

    final payTo =
        _provider == 'qmoney'
            ? _qmoneyPayTo
            : _provider == 'card'
            ? 'Card (coming soon)'
            : _wavePayTo;

    final instruction =
        _provider == 'card'
            ? 'Card payments aren’t connected yet. For now, switch to Mobile money.'
            : 'Send D ${amount.toStringAsFixed(0)} to $payTo, then put your reference below.';

    final insets = MediaQuery.viewInsetsOf(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: _brandCharcoal,
        elevation: 0,
        title: const Text('Payment'),
      ),

      // ✅ Scrollable content = no overflow
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Complete payment',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _brandCharcoal,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Ride ${widget.rideId.length >= 6 ? widget.rideId.substring(0, 6) : widget.rideId} • Amount: D ${amount.toStringAsFixed(0)}',
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Choose provider',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _brandCharcoal,
                      ),
                    ),
                    const SizedBox(height: 10),

                    if (widget.paymentMethod != 'card') ...[
                      _providerTile(
                        keyName: 'wave',
                        title: 'Wave',
                        subtitle: 'Pay to: $_wavePayTo',
                        icon: Icons.waves,
                      ),
                      const SizedBox(height: 10),
                      _providerTile(
                        keyName: 'qmoney',
                        title: 'QMoney',
                        subtitle: 'Pay to: $_qmoneyPayTo',
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                    ] else ...[
                      _providerTile(
                        keyName: 'card',
                        title: 'Card',
                        subtitle: 'Not wired yet (placeholder)',
                        icon: Icons.credit_card,
                      ),
                    ],

                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF6F8),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _brandPink.withOpacity(0.25)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline, color: _brandPink),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              instruction,
                              style: const TextStyle(
                                color: _brandCharcoal,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),
                    TextField(
                      controller: _payerPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: 'Your phone (optional)',
                        hintText: '+220 3xx xxxx',
                        filled: true,
                        fillColor: const Color(0xFFF4F4F6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      enabled: !_submitting,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _referenceCtrl,
                      decoration: InputDecoration(
                        labelText: 'Reference',
                        hintText: 'TTRIP-xxxxxx',
                        filled: true,
                        fillColor: const Color(0xFFF4F4F6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      enabled: !_submitting,
                    ),

                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: const TextStyle(color: Colors.red, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),

      // ✅ Fixed bottom button (no overflow) + moves up with keyboard
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + insets.bottom),
          child: SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              onPressed: _submitting ? null : _markAsPaid,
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
                      : const Text(
                        'I have paid',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
            ),
          ),
        ),
      ),
    );
  }
}
