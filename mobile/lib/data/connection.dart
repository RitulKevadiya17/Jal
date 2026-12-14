import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_state.dart';
import 'models.dart';

/// First connection between a customer and a delivery partner.
///
/// In production this lives on the server (table `partner_connections`):
///   customer pays (payment AUTHORIZED, not captured) -> request goes to the partner
///   -> partner accepts within `partner_accept_window_min` -> payment captured, route assigned
///   -> partner declines / time runs out -> hold released, customer picks another partner.
///
/// The app keeps the customer's latest connection here (filled from the server).
enum ConnStatus { none, requested, accepted, declined, cancelled }

class ConnectionState {
  const ConnectionState({
    this.status = ConnStatus.none,
    this.customerPhone,
    this.customerName = '',
    this.partnerId,
    this.address,
    this.tier = Tier.standard,
    this.planJars = 27,
    this.amountHeld = 0,
    this.requestedAt,
    this.respondBy,
    this.rider,
    this.firstDelivery,
    this.declineReason,
    this.snapshot,
    this.partnerOverride,
  });
  final ConnStatus status;
  final String? customerPhone, partnerId, rider, declineReason;
  final String customerName;
  final Address? address;
  final Tier tier;
  final int planJars, amountHeld;
  final DateTime? requestedAt, respondBy, firstDelivery;

  /// The customer's app state at purchase time (stands in for the server copy).
  final AppState? snapshot;
  final Partner? partnerOverride;

  Partner? get partner => partnerOverride;

  ConnectionState copyWith({ConnStatus? status, String? rider, DateTime? firstDelivery, String? declineReason, AppState? snapshot}) => ConnectionState(
        status: status ?? this.status,
        customerPhone: customerPhone,
        customerName: customerName,
        partnerId: partnerId,
        address: address,
        tier: tier,
        planJars: planJars,
        amountHeld: amountHeld,
        requestedAt: requestedAt,
        respondBy: respondBy,
        rider: rider ?? this.rider,
        firstDelivery: firstDelivery ?? this.firstDelivery,
        declineReason: declineReason ?? this.declineReason,
        snapshot: snapshot ?? this.snapshot,
        partnerOverride: partnerOverride,
      );
}

class ConnectionController extends Notifier<ConnectionState> {
  /// Admin setting `partner_accept_window_min`.
  static const acceptWindow = Duration(minutes: 120);

  @override
  ConnectionState build() => const ConnectionState();

  /// Customer has seen the result and moved on (e.g. chose another partner).
  void clear() => state = const ConnectionState();

  /// Online mode: the server's latest connection for this customer.
  void fromServer(Map<String, dynamic>? j, AppState customer) {
    if (j == null) {
      state = const ConnectionState();
      return;
    }
    final st = switch ('${j['status']}') {
      'requested' => ConnStatus.requested,
      'accepted' => ConnStatus.accepted,
      'declined' || 'expired' => ConnStatus.declined,
      'cancelled' => ConnStatus.cancelled,
      _ => ConnStatus.none,
    };
    DateTime? d(dynamic v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
    final reason = switch ('${j['declineReason']}') {
      'capacity_full' => 'Capacity full',
      'outside_area' => 'Outside my area',
      'floor_not_served' => 'Floor not served',
      'null' => j['status'] == 'expired' ? 'No answer in time' : null,
      _ => 'Other',
    };
    state = ConnectionState(
      status: st,
      customerPhone: customer.phone,
      customerName: customer.name,
      partnerId: '${j['partnerId']}',
      address: customer.address,
      tier: customer.subscription?.tier ?? customer.tier,
      planJars: customer.subscription?.plan.jars ?? customer.plan.jars,
      amountHeld: j['amountHeld'] as int? ?? 0,
      requestedAt: d(j['requestedAt']),
      respondBy: d(j['respondBy']),
      rider: j['rider'] as String?,
      firstDelivery: d(j['firstDelivery']),
      declineReason: reason,
      partnerOverride: customer.partner,
    );
  }
}

final connectionProvider = NotifierProvider<ConnectionController, ConnectionState>(ConnectionController.new);

