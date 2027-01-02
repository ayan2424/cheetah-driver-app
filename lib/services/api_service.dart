import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../utils/constants.dart';
import '../models/parcel_model.dart';

/// [ApiService] acts as the central HTTP communication bridge between the Flutter mobile
/// client and the Cheetah Logistics backend (PHP/MySQLi REST endpoints).
///
/// Architectural Principles:
/// 1. Security & Token Authentication:
///    Every authenticated endpoint expects a standard Bearer token in the `Authorization`
///    header. On the server side, the plain token is SHA-256 hashed and matched against
///    `users.api_token_hash` with active expiry checks (`api_token_expires_at > NOW()`).
/// 2. Fault-Tolerant Response Parsing:
///    Field couriers frequently encounter intermittent cellular coverage and captive Wi-Fi
///    portals that return HTML error pages instead of JSON. `_decodeResponse` rigorously
///    guards against HTML body bleed and malformed JSON payloads.
/// 3. Bounded Request Timeouts:
///    Field operations require rapid failure feedback (15-second cutoff) so that pending
///    Proof of Delivery (POD) actions can gracefully fall back to the encrypted offline queue
///    rather than hanging the courier's UI in dead zones.
class ApiService {
  /// 15-second strict timeout for field operations to prevent indefinite UI blocking
  /// in remote delivery zones with spotty LTE/3G reception.
  static const _requestTimeout = Duration(seconds: 15);

  /// Generates standardized Bearer authorization headers required by Cheetah API routes.
  static Map<String, String> _authHeaders(String token) => {
    'Authorization': 'Bearer $token',
    'Accept': 'application/json',
  };

  /// Sanitizes and validates raw HTTP responses.
  ///
  /// Prevents runtime JSON decoding exceptions when firewalls, reverse proxies,
  /// or PHP fatal errors output raw HTML error documents instead of JSON.
  static Map<String, dynamic> _decodeResponse(http.Response response) {
    // Detect HTML responses (e.g. gateway timeout, 404 HTML, or PHP error output)
    if (response.body.trim().startsWith('<')) {
      return {
        'success': false,
        'error': 'The server returned an invalid response. Please try again.',
        'retryable': response.statusCode >= 500,
        'http_status': response.statusCode,
      };
    }

    try {
      final decoded = json.decode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return {
          'success': false,
          'error': 'Unexpected response format received from server.',
          'http_status': response.statusCode,
        };
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return {
          ...decoded,
          'success': false,
          // Some endpoints report errors under `message`, not `error`.
          'error':
              decoded['error'] ??
              decoded['message'] ??
              'The request could not be completed.',
          'retryable':
              response.statusCode == 408 ||
              response.statusCode == 429 ||
              response.statusCode >= 500,
          'http_status': response.statusCode,
        };
      }
      // A 200 can still be an application error ({error: ...} without a
      // success flag, or {status: 'error', message: ...}). Normalize it so
      // callers only ever check `success`.
      if (decoded['success'] == null &&
          (decoded['error'] != null || decoded['status'] == 'error')) {
        return {
          ...decoded,
          'success': false,
          'error':
              decoded['error'] ??
              decoded['message'] ??
              'The request could not be completed.',
          'http_status': response.statusCode,
        };
      }
      return {...decoded, 'http_status': response.statusCode};
    } catch (_) {
      return {
        'success': false,
        'error': 'Failed to process server response. Please verify connection.',
        'http_status': response.statusCode,
      };
    }
  }

  /// Authenticates courier drivers and warehouse pickers against `api/v1/driver/login.php`.
  ///
  /// On successful authentication:
  /// - Server issues a 30-day cryptographically secure Bearer token.
  /// - Returns user role (`driver` vs `picker`) which dictates bottom navigation hierarchy.
  /// - Returns assigned branch scoping data (branch ID, city, hub name).
  static Future<Map<String, dynamic>> login(
    String email,
    String password,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.apiUrl}login.php'),
            body: {'email': email, 'password': password},
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {
        'success': false,
        'error': 'Connection failed. Please check your internet and try again.',
      };
    }
  }

  /// Fetches real-time Cash on Delivery (COD) balance and payout history from `get_wallet.php`.
  ///
  /// Cheetah Business Rule:
  /// Drivers collect cash upon delivering COD shipments. This endpoint retrieves the driver's
  /// unremitted cash ledger, allowing both the driver and branch supervisor to reconcile
  /// collected funds before end-of-shift cash drop-off.
  static Future<Map<String, dynamic>> fetchDriverWallet({
    required String token,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.apiUrl}get_wallet.php'),
            headers: _authHeaders(token),
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {
        'success': false,
        'error': 'Unable to synchronize wallet data. Please try again.',
      };
    }
  }

  /// Triggers automated password recovery email dispatch from `forgot_password.php`.
  static Future<Map<String, dynamic>> forgotPassword(String email) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.apiUrl}forgot_password.php'),
            body: {'email': email},
          )
          .timeout(_requestTimeout);
      final data = _decodeResponse(response);
      return {
        'success': data['status'] == 'success',
        'message':
            data['message'] ??
            'Check your email for password reset instructions.',
      };
    } catch (_) {
      return {
        'success': false,
        'message': 'Connection error. Please try again later.',
      };
    }
  }

  /// Retrieves authenticated user profile, avatar, assigned vehicle, and branch details.
  static Future<Map<String, dynamic>> fetchProfile(String token) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.apiUrl}get_profile.php'),
            headers: _authHeaders(token),
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {
        'success': false,
        'error': 'Failed to load profile. Please check your network.',
      };
    }
  }

  /// Fetches assigned delivery manifests and daily performance metrics from `get_parcels.php`.
  ///
  /// Cheetah Driver Isolation Rule:
  /// The server enforces strict SQL scoping (`WHERE driver_id = :authenticated_user_id`),
  /// ensuring couriers only receive shipments specifically dispatched to their manifest.
  /// Summary statistics (outForDelivery, inTransit, deliveredToday, codTotal) are aggregated
  /// in the same payload to minimize network roundtrips for battery preservation.
  static Future<Map<String, dynamic>> fetchParcels(
    String token, {
    int page = 1,
    int perPage = 100,
  }) async {
    try {
      // Pagination (M-11): page/per_page go in both the query string
      // and the POST body so the server can read them either way
      // ($_GET/$_POST/$_REQUEST). Older servers ignore them and
      // return their single page with has_more as before.
      final response = await http
          .post(
            Uri.parse('${AppConstants.apiUrl}get_parcels.php').replace(
              queryParameters: {'page': '$page', 'per_page': '$perPage'},
            ),
            headers: _authHeaders(token),
            body: {'page': '$page', 'per_page': '$perPage'},
          )
          .timeout(_requestTimeout);
      final data = _decodeResponse(response);
      if (data['success'] == true) {
        final rawParcels = data['parcels'];
        final rawStats = data['stats'];
        if (rawParcels is! List || rawStats is! Map) {
          return {
            'success': false,
            'error':
                'The server sent an unexpected parcel list. '
                'Please update the app or contact dispatch.',
            'http_status': data['http_status'],
          };
        }
        final List<ParcelModel> parcels = rawParcels
            .whereType<Map>()
            .map((p) => ParcelModel.fromJson(Map<String, dynamic>.from(p)))
            .toList();
        final ParcelStats stats = ParcelStats.fromJson(
          Map<String, dynamic>.from(rawStats),
        );
        return {
          'success': true,
          'parcels': parcels,
          'stats': stats,
          // Server pagination contract: total + has_more (total_assigned
          // kept for older servers). Tolerate string/number encodings.
          'total': data['total'] ?? data['total_assigned'],
          'total_assigned': data['total_assigned'] ?? data['total'],
          'has_more':
              data['has_more'] == true ||
              data['has_more'] == 'true' ||
              data['has_more'] == 1,
          'page': data['page'] ?? page,
          'per_page': data['per_page'] ?? perPage,
        };
      }
      return {
        'success': false,
        'error': data['error'] ?? 'Failed to fetch parcels',
        'http_status': data['http_status'],
      };
    } catch (_) {
      return {
        'success': false,
        'error': 'Network error while fetching parcels. Will retry shortly.',
      };
    }
  }

  /// Submits Proof of Delivery (POD) evidence and advances parcel status via `update_status.php`.
  ///
  /// Multipart Transmission Details:
  /// - `photo`: JPEG/PNG raster of package delivered at recipient address. Server applies a
  ///   cryptographic non-repudiation watermark overlay (Tracking #, UTC Timestamp, Driver Name).
  /// - `signature`: Vector signature pad export (PNG bytes) confirming recipient acknowledgment.
  /// - `delivery_otp`: Six-digit recipient code for every new delivery.
  /// - `cashCollected`: Actual cash taken from the receiver on a COD
  ///   delivery, sent as `cash_collected`. Omit only for non-COD parcels;
  ///   the server defaults an omitted value to the expected COD amount.
  /// - `receiver_name` & `description`: Recorded for customer audit trail and dispatch tracking.
  ///
  /// Security Enforcement:
  /// The endpoint strictly validates driver ownership, legal state transitions (e.g. Out for Delivery -> Delivered),
  /// and branch assignment before updating the database.
  static Future<Map<String, dynamic>> updateStatusWithPod({
    required String token,
    required String parcelId,
    required String trackingNumber,
    required String status,
    required String receiverName,
    required String description,
    String? deliveryOtp,
    File? photoFile,
    Uint8List? signatureBytes,
    double? deliveryLatitude,
    double? deliveryLongitude,
    double? cashCollected,
    double? expectedAtCapture,
    String? clientRequestId,
  }) async {
    try {
      var request = http.MultipartRequest(
        'POST',
        Uri.parse('${AppConstants.apiUrl}update_status.php'),
      );
      request.headers.addAll(_authHeaders(token));

      request.fields['parcel_id'] = parcelId;
      request.fields['tracking_number'] = trackingNumber;
      request.fields['status'] = status;
      request.fields['receiver_name'] = receiverName;
      request.fields['description'] = description;
      if (clientRequestId != null && clientRequestId.isNotEmpty) {
        // Lets the server recognize a retried submission (e.g. the first
        // response was lost) instead of recording the delivery twice.
        request.fields['client_request_id'] = clientRequestId;
      }

      if (deliveryOtp != null && deliveryOtp.isNotEmpty) {
        request.fields['delivery_otp'] = deliveryOtp;
      }
      if (cashCollected != null) {
        request.fields['cash_collected'] = cashCollected.toStringAsFixed(2);
      }
      if (expectedAtCapture != null) {
        request.fields['expected_cash_at_capture'] =
            expectedAtCapture.toStringAsFixed(2);
      }
      if (deliveryLatitude != null && deliveryLongitude != null) {
        request.fields['delivery_latitude'] = deliveryLatitude.toStringAsFixed(
          8,
        );
        request.fields['delivery_longitude'] = deliveryLongitude
            .toStringAsFixed(8);
      }

      if (photoFile != null) {
        request.files.add(
          await http.MultipartFile.fromPath('photo', photoFile.path),
        );
      }

      if (signatureBytes != null) {
        request.files.add(
          http.MultipartFile.fromBytes(
            'signature',
            signatureBytes,
            filename: 'signature.png',
          ),
        );
      }

      var streamedResponse = await request.send().timeout(_requestTimeout);
      var response = await http.Response.fromStream(
        streamedResponse,
      ).timeout(_requestTimeout);
      return _decodeResponse(response);
    } on TimeoutException {
      return {
        'success': false,
        'error':
            'The server took too long to respond. '
            'Saved to offline queue if offline.',
        'retryable': true,
      };
    } on HandshakeException {
      return {
        'success': false,
        'error':
            'Secure connection failed. The server SSL certificate '
            'may be invalid — contact dispatch.',
        'retryable': false,
      };
    } catch (_) {
      return {
        'success': false,
        'error': 'Failed to submit POD. Saved to offline queue if offline.',
        'retryable': true,
      };
    }
  }

  /// Updates driver profile information and profile photo/avatar preset via `update_profile.php`.
  static Future<Map<String, dynamic>> updateProfile({
    required String token,
    File? avatarFile,
    String? presetAvatar,
    String? name,
    String? phone,
  }) async {
    try {
      var request = http.MultipartRequest(
        'POST',
        Uri.parse('${AppConstants.apiUrl}update_profile.php'),
      );
      request.headers.addAll(_authHeaders(token));

      if (name != null && name.isNotEmpty) request.fields['name'] = name;
      if (phone != null && phone.isNotEmpty) request.fields['phone'] = phone;
      if (presetAvatar != null && presetAvatar.isNotEmpty) {
        request.fields['preset_avatar'] = presetAvatar;
      }

      if (avatarFile != null) {
        request.files.add(
          await http.MultipartFile.fromPath('profile_image', avatarFile.path),
        );
      }

      var streamedResponse = await request.send().timeout(_requestTimeout);
      var response = await http.Response.fromStream(
        streamedResponse,
      ).timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {
        'success': false,
        'error': 'Failed to update profile. Please try again.',
      };
    }
  }

  /// Updates account authentication password with current credential validation.
  static Future<Map<String, dynamic>> changePassword({
    required String token,
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.apiUrl}change_password.php'),
            headers: _authHeaders(token),
            body: {
              'current_password': currentPassword,
              'new_password': newPassword,
            },
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {
        'success': false,
        'error': 'Failed to change password. Please verify connection.',
      };
    }
  }

  /// Transmits live telemetry (GPS coordinates & device GPS sensor status) to `update_location.php`.
  ///
  /// Telemetry Strategy:
  /// - `gps_enabled`: Sent as `0` if driver turns off hardware GPS, immediately alerting dispatcher
  ///   on the live operations map that tracking was suppressed.
  /// - `latitude` & `longitude`: High-accuracy coordinates sampled at a 30-second interval
  ///   to power customer live-tracking links while preserving device battery life.
  static Future<Map<String, dynamic>> updateLocation({
    required String token,
    double? latitude,
    double? longitude,
    int gpsEnabled = 1,
  }) async {
    try {
      final Map<String, String> body = {'gps_enabled': gpsEnabled.toString()};
      if (latitude != null) body['latitude'] = latitude.toString();
      if (longitude != null) body['longitude'] = longitude.toString();

      final response = await http
          .post(
            Uri.parse('${AppConstants.apiUrl}update_location.php'),
            headers: _authHeaders(token),
            body: body,
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {'success': false, 'transport_failure': true, 'error': 'Failed to send GPS telemetry.'};
    }
  }

  /// Fetches assigned warehouse pick tasks from Cheetah WMS endpoint `wms_get_pick_tasks.php`.
  ///
  /// Warehouse Picker Role Integration:
  /// Used by warehouse pickers to view batch order picking lists, target bin/shelf locations
  /// (Zone -> Aisle -> Shelf -> Bin), item SKUs, and required unit quantities.
  static Future<Map<String, dynamic>> fetchPickTasks(String token) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.pickerApiUrl}wms_get_pick_tasks.php'),
            headers: _authHeaders(token),
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {
        'success': false,
        'error':
            'Failed to load warehouse pick tasks. Please check your network.',
      };
    }
  }

  /// Updates warehouse picking task execution status via `wms_update_task.php`.
  ///
  /// State Flow in Cheetah WMS:
  /// 1. `Pending`: Task assigned to picker; awaiting physical bin traversal.
  /// 2. `In Progress`: Picker actively scanning SKU barcodes at shelf.
  /// 3. `Completed`: All items picked and verified; triggers sales order transition to `Prepared`
  ///    state for packaging and driver manifest assignment.
  static Future<Map<String, dynamic>> updatePickTaskStatus({
    required String token,
    required int taskId,
    required String status,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.pickerApiUrl}wms_update_task.php'),
            headers: {
              ..._authHeaders(token),
              'Content-Type': 'application/json',
            },
            body: json.encode({'task_id': taskId, 'status': status}),
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {
        'success': false,
        'error': 'Failed to update WMS task status. Please retry.',
        'retryable': true,
        'network_error': true,
      };
    }
  }

  /// Records one line item's picked quantity via `wms_pick_item.php`.
  ///
  /// Item-level picking contract:
  /// - `quantity_picked` may be less than required only with a
  ///   `short_reason` (item_missing / damaged / wrong_location /
  ///   insufficient_stock); the server then marks the item
  ///   `Short Picked`, otherwise `Picked`.
  /// - `scanned_code`, when sent, must match the item barcode/SKU or
  ///   its shelf/bin code; the server rejects a mismatch with
  ///   `error_code: wrong_scan`.
  /// - `client_event_id` makes an offline retry idempotent: if the
  ///   first response was lost, resending the same event must not
  ///   record the pick twice.
  /// - Success returns the updated `item` and `task_progress`.
  ///
  /// Network/timeout failures carry `network_error: true` and
  /// `retryable: true` (no `http_status`) so the controller can put
  /// the pick in the encrypted offline queue instead of losing it.
  static Future<Map<String, dynamic>> pickItem({
    required String token,
    required int taskId,
    required int itemId,
    required int quantityPicked,
    String? shortReason,
    String? scannedCode,
    String? clientEventId,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.pickerApiUrl}wms_pick_item.php'),
            headers: {
              ..._authHeaders(token),
              'Content-Type': 'application/json',
            },
            body: json.encode({
              'task_id': taskId,
              'item_id': itemId,
              'quantity_picked': quantityPicked,
              if (shortReason != null && shortReason.isNotEmpty)
                'short_reason': shortReason,
              if (scannedCode != null && scannedCode.isNotEmpty)
                'scanned_code': scannedCode,
              if (clientEventId != null && clientEventId.isNotEmpty)
                'client_event_id': clientEventId,
            }),
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {
        'success': false,
        'error':
            'Could not reach the server. The pick will be saved '
            'offline and synced when internet returns.',
        'retryable': true,
        'network_error': true,
      };
    }
  }

  /// Invalidates active Bearer token on the server upon driver or picker logout.
  static Future<Map<String, dynamic>> logout(String token) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.apiUrl}logout.php'),
            headers: _authHeaders(token),
          )
          .timeout(_requestTimeout);
      return _decodeResponse(response);
    } catch (_) {
      return {'success': false, 'error': 'Failed to reach server for logout.'};
    }
  }
}
