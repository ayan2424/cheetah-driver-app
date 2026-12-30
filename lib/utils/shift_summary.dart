import '../models/parcel_model.dart';
import 'money_format.dart';

/// Builds the WhatsApp shift-handover message from the server-wide
/// [ParcelStats] only (Astra H10).
///
/// The old message folded just the parcels loaded on the phone and
/// counted every loaded delivered COD parcel regardless of date, so
/// cash on an unloaded page was omitted and yesterday's deliveries
/// were reported as today's shift. Every number here now comes from
/// the server aggregate that covers all assigned parcels:
///
/// - cash in hand is `stats.codTotal` (delivered, unsettled COD,
///   counts only, with a warning for older servers);
/// - delivered count is `stats.deliveredToday`, labelled as all
///   deliveries today (it is not COD-only, so it must not claim to
///   be);
/// - COD-only counts/cash appear only when the server sends the
///   optional fields (`cod_delivered_today`, `cod_unsettled_count`,
///   `cod_cash_collected_today`, `cod_carried_balance`). When a
///   field is absent the line is omitted rather than filled with a
///   loaded-rows guess that would be wrong.
String buildShiftHandoverSummary({
  required String companyName,
  required String appName,
  required String riderName,
  required String branchName,
  required String date,
  required String currencyCode,
  required ParcelStats stats,
}) {
  final lines = <String>[
    '📦 *$companyName — Driver Shift Handover*',
    '👤 *Driver:* $riderName',
    '🏢 *Branch:* $branchName',
    '📅 *Date:* $date',
    '━━━━━━━━━━━━━━━━━',
    '✅ *Delivered Today:* ${stats.deliveredToday}',
    if (stats.codDeliveredToday != null)
      '🧾 *COD Delivered Today:* ${stats.codDeliveredToday}',
    if (stats.codCashCollectedToday != null)
      '💰 *COD Cash Collected Today:* '
          '${formatMoney(stats.codCashCollectedToday!, currencyCode)}',
    if (stats.codCarriedBalance != null)
      '↩️ *Carried From Earlier Days (unsettled):* '
          '${formatMoney(stats.codCarriedBalance!, currencyCode)}',
    '💵 *COD Cash In Hand (unsettled):* '
        '${formatMoney(stats.codTotal, currencyCode)}',
    if (stats.cashWarning case final warning?) '⚠️ $warning',
    if (stats.codUnsettledCount != null)
      '⏳ *Pending Settlement:* ${stats.codUnsettledCount} parcels',
    '━━━━━━━━━━━━━━━━━',
    '_Handover report generated via $appName Mobile App_',
  ];
  return lines.join('\n');
}
