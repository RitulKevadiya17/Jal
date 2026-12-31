import 'dart:async';

import 'package:flutter/material.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../core/format.dart';
import '../core/ui.dart';
import 'api.dart';
import 'json.dart';
import 'session.dart';

/// Pays a payment the server created (plan, renewal, bulk or live order).
/// Returns true once the money is held. Every payment screen calls only this.
///
/// - "test": no Razorpay keys on the server yet. A confirm step, no real money.
/// - "free": free bottles cover the whole bill. Nothing to pay.
/// - "razorpay": Razorpay checkout (UPI, cards, net banking). The money is authorised (held) and the
///   server captures it only when the partner accepts; otherwise Razorpay returns it in 5–7 working
///   days. If the app closes before it can tell the server, the server's webhook still records it.
Future<bool> payNow(BuildContext context, Json payment) async {
  switch (payment.s('gateway')) {
    case 'test':
      final ok = await confirm(context,
          title: 'Test payment',
          text: 'Payments are in test mode, so no real money moves. Pay ${rupee(payment.i('amount'))} to continue?',
          ok: 'Pay ${rupee(payment.i('amount'))}');
      if (!ok) return false;
      return _confirm(payment, {});
    case 'free':
      return _confirm(payment, {});
    case 'razorpay':
      return _razorpay(payment);
    default:
      toast('This payment can’t be finished. Please start again.');
      return false;
  }
}

Future<bool> _razorpay(Json payment) async {
  final key = payment.sOrNull('keyId');
  final order = payment.sOrNull('order');
  if (key == null || order == null) {
    toast('This payment can’t be finished. Please start again.');
    return false;
  }
  final rp = Razorpay();
  final done = Completer<bool>();
  rp.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) async {
    if (done.isCompleted) return;
    done.complete(await _confirm(payment, {'gatewayPaymentId': r.paymentId, 'signature': r.signature}));
  });
  rp.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
    if (done.isCompleted) return;
    // Code 2 is "cancelled by the person"; anything else is a real failure.
    toast(r.code == Razorpay.PAYMENT_CANCELLED ? 'Payment cancelled. No money was taken.' : 'Payment did not go through. No money was taken. Please try again.');
    done.complete(false);
  });
  rp.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse r) {
    // Wallet apps finish the payment themselves; the server hears about it from Razorpay.
    toast('Finish the payment in ${r.walletName ?? 'the wallet app'}. We’ll update this screen when it’s done.');
  });
  final user = session.me?.m('user') ?? session.pme?.m('user') ?? {};
  try {
    rp.open({
      'key': key,
      'order_id': order,
      'amount': payment.i('amount'),
      'currency': 'INR',
      'name': 'JalLink',
      'description': 'Water jar plan',
      'prefill': {'contact': user.s('phone').replaceAll('+', ''), if (user.sOrNull('email') != null) 'email': user.s('email')},
      'theme': {'color': '#0449A0'},
      'retry': {'enabled': true, 'max_count': 2},
      'send_sms_hash': true,
    });
  } catch (_) {
    toast('Could not open the payment screen. Please try again.');
    rp.clear();
    return false;
  }
  try {
    return await done.future;
  } finally {
    rp.clear();
  }
}

Future<bool> _confirm(Json payment, Map<String, dynamic> proof) async {
  final r = await run(() => api.post('/payments/${payment.s('id')}/confirm', proof));
  return r != null;
}

/// True once the server takes real payments (Razorpay keys set).
bool get livePayments => (session.me?.m('config') ?? const {})['payments'] == 'razorpay';

/// What happens to held money when no partner takes the order. With real payments Razorpay returns
/// it by itself; in test mode nothing moved.
String moneyBack() => livePayments ? 'Your money comes back to you in 5–7 working days.' : 'No money was taken.';
