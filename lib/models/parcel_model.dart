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
  /// Null when the server did not send the field (legacy rows /
  /// pre-migration installs send NULL). A recorded 0 is a real
  /// zero-COD booking and must never fall back to the legacy
  /// `amount` mirror (Astra H08).
  final double? codAmount;

  /// Server-computed expected cash (`expected_cash` = cod_amount, with a
  /// legacy fallback). Null when the server did not send the field.
  /// This is the default for the cash-collected input.
  final double? expectedCash;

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
    this.codAmount,
    this.expectedCash,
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

  /// Parses a money field keeping "absent" distinct from a recorded
  /// zero (Astra H08): a missing key, JSON null (pre-migration
  /// installs), empty string or non-numeric value is null; an
  /// explicit 0 stays 0.
  static double? _parseMoneyField(Map<String, dynamic> json, String key) {
    if (!json.containsKey(key)) return null;
    final value = json[key];
    if (value == null) return null;
    if (value is num) return value.isFinite ? value.toDouble() : null;
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    final parsed = double.tryParse(text);
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }

  static int? _parseOptionalCount(Map<String, dynamic> json, String key) {
    if (!json.containsKey(key) || json[key] == null) return null;
    final value = json[key];
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim());
  }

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
          (json['parcel_description'] ?? json['description'])?.toString() ?? '',
      expectedDeliveryDate: json['expected_delivery_date']?.toString() ?? '',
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
      codAmount: _parseMoneyField(json, 'cod_amount'),
      expectedCash: _parseMoneyField(json, 'expected_cash'),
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

  /// Amount the rider should collect on a COD delivery.
  ///
  /// `cod_amount` is the money-core source of truth, so a recorded
  /// value — including an explicit 0 — always wins; `expected_cash`
  /// is only the server's derivation of it (older servers derived a
  /// positive mirror for zero-COD rows, Astra H08). The legacy
  /// `amount` mirror is used only when neither field was sent at
  /// all (legacy rows whose split was never recorded).
  double get codDue {
    if (!isCod || codSettled) return 0.0;
    final recorded = codAmount ?? expectedCash;
    if (recorded != null) return recorded > 0 ? recorded : 0.0;
    return amount > 0 ? amount : 0.0;
  }

  String get paymentInstruction {
    // Explicit zero-COD: never tell the rider to collect (H08).
    if (isCod &&
        !codSettled &&
        codDue == 0 &&
        (codAmount != null || expectedCash != null)) {
      return 'COD — no cash to collect';
    }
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
  bool get canStartDelivery => status == 'Picked Up' || status == 'In Transit';

  bool get canPickUp => status == 'Pending';

  bool get isOutForDelivery => status == 'Out for Delivery';

  /// Cash actually in the rider's hand for this parcel: the counted
  /// `cash_collected` after delivery, otherwise the amount still due.
  /// Settlement displays must use this, never the legacy `amount` mirror.
  double get cashInHand => cashCollected ?? codDue;

  bool get hasReceiverCoordinates =>
      receiverLatitude != null && receiverLongitude != null;
}

/// Server-wide assignment statistics from `get_parcels.php`. The
/// aggregate covers every assigned parcel, not only the loaded
/// page, so cash totals, the shift handover and live-location
/// state must read these instead of folding loaded rows
/// (Astra H10/H12).
class ParcelStats {
  final int outForDelivery;
  final int inTransit;
  final int pendingPickups;

  /// All parcels delivered today (not COD-only).
  final int deliveredToday;

  /// Delivered, unsettled COD cash in hand across all assignments.
  final double codTotal;

  /// Optional server fields (null until the server sends them):
  /// COD parcels delivered today, unsettled COD parcel count, COD
  /// cash collected today and unsettled cash carried from earlier
  /// days. Null means "unknown" — the UI omits those lines instead
  /// of guessing from loaded rows.
  final String? shiftDate;
  final String? currencyCode;
  final bool hasActiveCount;
  final int? codDeliveredToday;
  final int? codUnsettledCount;
  final double? codCashCollectedToday;
  final double? codCarriedBalance;

  ParcelStats({
    required this.outForDelivery,
    required this.inTransit,
    this.pendingPickups = 0,
    required this.deliveredToday,
    required this.codTotal,
    this.shiftDate,
    this.currencyCode,
    this.hasActiveCount = false,
    this.codDeliveredToday,
    this.codUnsettledCount,
    this.codCashCollectedToday,
    this.codCarriedBalance,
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
      shiftDate: json['shift_date']?.toString(),
      currencyCode: json['currency_code']?.toString(),
      hasActiveCount:
          ParcelModel._parseOptionalCount(json, 'out_for_delivery') != null,
      codDeliveredToday: ParcelModel._parseOptionalCount(
        json,
        'cod_delivered_today',
      ),
      codUnsettledCount: ParcelModel._parseOptionalCount(
        json,
        'cod_unsettled_count',
      ),
      codCashCollectedToday: ParcelModel._parseMoneyField(
        json,
        'cod_cash_collected_today',
      ),
      codCarriedBalance: ParcelModel._parseMoneyField(
        json,
        'cod_carried_balance',
      ),
    );
  }
}

/// True when the rider has an active Out for Delivery parcel,
/// judged by the server-wide count, falling back to loaded rows (Astra H12).
/// Loaded rows alone miss an active delivery sitting beyond the
/// first page (e.g. 100 pending parcels ahead of it), which kept
/// live-location sharing off; the loaded-row check stays as a
/// fallback for servers whose aggregate is unavailable.
bool hasActiveOutForDelivery({
  required int? serverOutForDeliveryCount,
  required Iterable<ParcelModel> loadedParcels,
}) {
  if (serverOutForDeliveryCount != null) return serverOutForDeliveryCount > 0;
  return loadedParcels.any((p) => p.isOutForDelivery);
}
