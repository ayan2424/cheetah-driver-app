class ParcelModel {
  final int id;
  final String trackingNumber;
  final String senderName;
  final String senderPhone;
  final String senderAddress;
  final String serviceType;
  final String parcelDescription;
  final String expectedDeliveryDate;
  final double? weightKg;
  final bool isCodFlag;
  final String receiverName;
  final String receiverPhone;
  final String receiverAddress;
  final String status;
  final String paymentStatus;
  final bool codSettled;
  final double amount;

  /// Cash to collect from the receiver (money-core `cod_amount`).
  final double codAmount;

  /// Server-computed expected cash (`expected_cash` = cod_amount, with a
  /// legacy fallback). This is the default for the cash-collected input.
  final double expectedCash;

  /// Actual cash recorded at delivery (`cash_collected`), when known.
  final double? cashCollected;
  final String currencyCode;
  final String originBranchName;
  final String createdAt;
  final bool requiresOtp;

  /// True when a delivery OTP is required but the issued code has
  /// expired (or attempts ran out). The rider must reissue it by
  /// sending Out for Delivery again before POD can succeed.
  final bool otpExpired;

  /// Stop number in today's approved Smart Route plan, when the server
  /// planned one. Enterprise sends `route_sequence`, Lite sends
  /// `route_order`; both are read so one app build works on either edition.
  final int? routeSequence;

  /// Straight-line distance from the previous stop in km, when planned.
  final double? routeLegKm;

  /// Receiver coordinates when the booking captured them. Used for exact
  /// map navigation instead of geocoding the address text.
  final double? receiverLatitude;
  final double? receiverLongitude;

  ParcelModel({
    required this.id,
    required this.trackingNumber,
    required this.senderName,
    this.senderPhone = '',
    this.senderAddress = '',
    this.serviceType = '',
    this.parcelDescription = '',
    this.expectedDeliveryDate = '',
    this.weightKg,
    this.isCodFlag = false,
    required this.receiverName,
    required this.receiverPhone,
    required this.receiverAddress,
    required this.status,
    required this.paymentStatus,
    required this.codSettled,
    required this.amount,
    this.codAmount = 0.0,
    this.expectedCash = 0.0,
    this.cashCollected,
    this.currencyCode = 'USD',
    required this.originBranchName,
    required this.createdAt,
    required this.requiresOtp,
    this.otpExpired = false,
    this.routeSequence,
    this.routeLegKm,
    this.receiverLatitude,
    this.receiverLongitude,
  });

  static bool _truthy(dynamic value) =>
      value == true || value == 1 || value == '1' || value == 'true';

  static double? _validCoordinate(dynamic value, double bound) {
    final parsed = double.tryParse(value?.toString() ?? '');
    if (parsed == null || !parsed.isFinite || parsed == 0) return null;
    if (parsed < -bound || parsed > bound) return null;
    return parsed;
  }

  factory ParcelModel.fromJson(Map<String, dynamic> json) {
    final rawCurrency = (json['currency_code'] ?? '').toString().trim();
    return ParcelModel(
      id: int.tryParse(json['id'].toString()) ?? 0,
      trackingNumber: json['tracking_number']?.toString() ?? '',
      senderName: json['sender_name']?.toString() ?? 'N/A',
      senderPhone: json['sender_phone']?.toString() ?? '',
      senderAddress: json['sender_address']?.toString() ?? '',
      serviceType: json['service_type']?.toString() ?? '',
      parcelDescription:
          (json['parcel_description'] ?? json['description'])
              ?.toString() ??
          '',
      expectedDeliveryDate:
          json['expected_delivery_date']?.toString() ?? '',
      weightKg: double.tryParse(json['weight'].toString()),
      isCodFlag:
          json['is_cod'].toString() == '1' ||
          json['payment_method']?.toString() == 'COD',
      receiverName: json['receiver_name']?.toString() ?? 'N/A',
      receiverPhone: json['receiver_phone']?.toString() ?? '',
      receiverAddress: json['receiver_address']?.toString() ?? 'N/A',
      status: json['status']?.toString() ?? 'Pending',
      paymentStatus: json['payment_status']?.toString() ?? 'Unpaid',
      codSettled: json['cod_settled'].toString() == '1',
      amount: double.tryParse(json['amount'].toString()) ?? 0.0,
      codAmount: double.tryParse(json['cod_amount'].toString()) ?? 0.0,
      expectedCash: double.tryParse(json['expected_cash'].toString()) ?? 0.0,
      cashCollected: double.tryParse(json['cash_collected'].toString()),
      currencyCode: rawCurrency.isNotEmpty ? rawCurrency : 'USD',
      originBranchName: json['origin_branch_name']?.toString() ?? 'Central Hub',
      createdAt: json['created_at']?.toString() ?? '',
      requiresOtp: _truthy(json['requires_otp']),
      otpExpired: _truthy(json['otp_expired']),
      routeSequence: int.tryParse(
        (json['route_sequence'] ?? json['route_order']).toString(),
      ),
      routeLegKm: double.tryParse(
        (json['route_leg_km'] ??
                json['leg_km'] ??
                json['distance_from_prev_km'])
            .toString(),
      ),
      receiverLatitude: _validCoordinate(json['receiver_latitude'], 90),
      receiverLongitude: _validCoordinate(json['receiver_longitude'], 180),
    );
  }

  /// COD is the only delivery payment the rider collects from the receiver.
  /// Unpaid means the sender/account invoice remains outstanding; it is not
  /// rider cash and must never enter the COD settlement flow.
  /// COD parcels stay COD after settlement flips payment_status to
  /// Paid — the cash log must keep showing them as settled, not vanish.
  bool get isCod => paymentStatus == 'COD' || isCodFlag;

  /// Amount the rider should collect on a COD delivery. Prefers the
  /// server's expected_cash, then cod_amount, then the legacy amount
  /// mirror (which equals the COD cash for COD parcels).
  double get codDue {
    if (!isCod || codSettled) return 0.0;
    if (expectedCash > 0) return expectedCash;
    if (codAmount > 0) return codAmount;
    return amount;
  }

  String get paymentInstruction {
    switch (paymentStatus) {
      case 'COD':
        return 'COD — collect from receiver';
      case 'Paid':
        return 'Prepaid — do not collect';
      default:
        return 'Sender invoice pending — do not collect';
    }
  }

  bool get isDelivered => status == 'Delivered';

  /// Terminal statuses can never move again (server transition guard).
  bool get isTerminal =>
      status == 'Delivered' || status == 'Returned' || status == 'Cancelled';

  /// The server only allows Out for Delivery from Picked Up / In Transit.
  bool get canStartDelivery =>
      status == 'Picked Up' || status == 'In Transit';

  bool get canPickUp => status == 'Pending';

  bool get isOutForDelivery => status == 'Out for Delivery';

  /// Cash actually in the rider's hand for this parcel: the counted
  /// `cash_collected` after delivery, otherwise the amount still due.
  /// Settlement displays must use this, never the legacy `amount` mirror.
  double get cashInHand => cashCollected ?? codDue;

  bool get hasReceiverCoordinates =>
      receiverLatitude != null && receiverLongitude != null;
}

class ParcelStats {
  final int outForDelivery;
  final int inTransit;
  final int pendingPickups;
  final int deliveredToday;
  final double codTotal;

  ParcelStats({
    required this.outForDelivery,
    required this.inTransit,
    this.pendingPickups = 0,
    required this.deliveredToday,
    required this.codTotal,
  });

  ParcelStats copyWithZero() => ParcelStats(
    outForDelivery: 0,
    inTransit: 0,
    deliveredToday: 0,
    codTotal: 0,
  );

  factory ParcelStats.fromJson(Map<String, dynamic> json) {
    return ParcelStats(
      outForDelivery: int.tryParse(json['out_for_delivery'].toString()) ?? 0,
      inTransit: int.tryParse(json['in_transit'].toString()) ?? 0,
      pendingPickups: int.tryParse(json['pending_pickups'].toString()) ?? 0,
      deliveredToday: int.tryParse(json['delivered_today'].toString()) ?? 0,
      codTotal: double.tryParse(json['cod_total'].toString()) ?? 0.0,
    );
  }
}
