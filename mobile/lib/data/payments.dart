import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/ui.dart';
import 'api.dart';
import 'json.dart';

/// Pays a payment the server created (plan, renewal or bulk order).
/// Returns true once the money is held. Every payment screen calls only this.
///
/// Test mode (no Razorpay keys on the server): a confirm step, no real money.
///
/// Turning on Razorpay (see docs/GO-LIVE.md, "Payments"):
///   1. Add `razorpay_flutter` to pubspec.yaml.
///   2. In [_razorpay] below: open Razorpay checkout with
///      key = payment['keyId'], order_id = payment['order'], amount = payment['amount'] (paise),
///      prefill contact = the customer's phone.
///   3. On success, call [_confirm] with the razorpay_payment_id and razorpay_signature.
///   The server checks the signature, holds the money, and captures it only when the partner accepts.
Future<bool> payNow(BuildContext context, Json payment) async {
  switch (payment.s('gateway')) {
    case 'test':
      final ok = await confirm(context,
          title: 'Test payment',
          text: 'Payments are in test mode, so no real money moves. Pay ${rupee(payment.i('amount'))} to continue?',
          ok: 'Pay ${rupee(payment.i('amount'))}');
      if (!ok) return false;
      return _confirm(payment, {});
    case 'razorpay':
      return _razorpay(context, payment);
    default:
      toast('This payment can’t be finished. Please start again.');
      return false;
  }
}

Future<bool> _razorpay(BuildContext context, Json payment) async {
  // Razorpay checkout is added together with the Razorpay account (step 2 above).
  toast('Online payment is being set up. Please try again later.');
  return false;
}

Future<bool> _confirm(Json payment, Map<String, dynamic> proof) async {
  final r = await run(() => api.post('/payments/${payment.s('id')}/confirm', proof));
  return r != null;
}
