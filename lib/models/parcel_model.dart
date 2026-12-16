class ParcelModel {
  final int id;
  final String trackingNumber;
  final String senderName;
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

  ParcelModel({
    required this.id,
    required this.trackingNumber,
    required this.senderName,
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
  });

  factory ParcelModel.fromJson(Map<String, dynamic> json) {
    final rawCurrency = (json['currency_code'] ?? '').toString().trim();
    return ParcelModel(
      id: int.tryParse(json['id'].toString()) ?? 0,
      trackingNumber: json['tracking_number'] ?? '',
      senderName: json['sender_name'] ?? 'N/A',
      receiverName: json['receiver_name'] ?? 'N/A',
      receiverPhone: json['receiver_phone'] ?? '',
      receiverAddress: json['receiver_address'] ?? 'N/A',
      status: json['status'] ?? 'Pending',
      paymentStatus: json['payment_status'] ?? 'Unpaid',
      codSettled: json['cod_settled'].toString() == '1',
      amount: double.tryParse(json['amount'].toString()) ?? 0.0,
      codAmount: double.tryParse(json['cod_amount'].toString()) ?? 0.0,
      expectedCash: double.tryParse(json['expected_cash'].toString()) ?? 0.0,
      cashCollected: double.tryParse(json['cash_collected'].toString()),
      currencyCode: rawCurrency.isNotEmpty ? rawCurrency : 'USD',
      originBranchName: json['origin_branch_name'] ?? 'Central Hub',
      createdAt: json['created_at'] ?? '',
      requiresOtp: json['requires_otp'] == true,
    );
  }

  /// COD is the only delivery payment the rider collects from the receiver.
  /// Unpaid means the sender/account invoice remains outstanding; it is not
  /// rider cash and must never enter the COD settlement flow.
  bool get isCod => paymentStatus == 'COD';

  /// Amount the rider should collect on a COD delivery. Prefers the
  /// server's expected_cash, then cod_amount, then the legacy amount
  /// mirror (which equals the COD cash for COD parcels).
  double get codDue {
    if (!isCod) return 0.0;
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
}

class ParcelStats {
  final int outForDelivery;
  final int inTransit;
  final int deliveredToday;
  final double codTotal;

  ParcelStats({
    required this.outForDelivery,
    required this.inTransit,
    required this.deliveredToday,
    required this.codTotal,
  });

  factory ParcelStats.fromJson(Map<String, dynamic> json) {
    return ParcelStats(
      outForDelivery: int.tryParse(json['out_for_delivery'].toString()) ?? 0,
      inTransit: int.tryParse(json['in_transit'].toString()) ?? 0,
      deliveredToday: int.tryParse(json['delivered_today'].toString()) ?? 0,
      codTotal: double.tryParse(json['cod_total'].toString()) ?? 0.0,
    );
  }
}
