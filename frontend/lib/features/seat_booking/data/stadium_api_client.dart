import 'dart:convert';
import 'backend_config.dart';
import 'realtime_transport.dart';
import '../domain/entities/stadium_models.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

class StadiumApiClient {
  final String apiBaseUrl;
  final String wsUrl;

  StadiumApiClient({String? apiBaseUrl, String? wsUrl})
    : apiBaseUrl = apiBaseUrl ?? BackendConfig.apiBaseUrl,
      wsUrl = wsUrl ?? BackendConfig.wsUrl;

  Future<List<MatchInfo>> fetchMatches() async {
    final json = await _requestJson('GET', '/stadium/matches');
    final rawMatches = json['matches'] as List<dynamic>? ?? const [];
    return rawMatches
        .map((e) => MatchInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<({MatchInfo match, List<StadiumStand> stands})> fetchMatchOverview({
    String? matchId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/stadium/match',
      query: matchId == null ? null : {'matchId': matchId},
    );
    final match = MatchInfo.fromJson(json['match'] as Map<String, dynamic>);
    final rawStands = json['stands'] as List<dynamic>? ?? const [];
    final stands = rawStands
        .map((e) => StadiumStand.fromJson(e as Map<String, dynamic>))
        .toList();
    return (match: match, stands: stands);
  }

  Future<List<SeatEntity>> fetchStandSeats(
    String standId, {
    required String userId,
    String? matchId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/stadium/stands/${Uri.encodeComponent(standId)}/seats',
      query: {'userId': userId, if (matchId != null) 'matchId': matchId},
    );
    final rawSeats = json['seats'] as List<dynamic>? ?? const [];
    return rawSeats
        .map((e) => SeatEntity.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<({List<SeatEntity> seats, int expiresAt, int lockTtlSeconds})>
  lockSeats(
    List<String> seatIds, {
    required String userId,
    String? matchId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/seats/lock',
      body: {
        if (matchId != null) 'matchId': matchId,
        'seatIds': seatIds,
        'userId': userId,
      },
    );
    return _parseLockResult(json);
  }

  Future<List<String>> unlockSeats(
    List<String> seatIds, {
    required String userId,
    String? matchId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/seats/unlock',
      body: {
        if (matchId != null) 'matchId': matchId,
        'seatIds': seatIds,
        'userId': userId,
      },
    );
    final ids = json['unlockedSeatIds'] as List<dynamic>? ?? const [];
    return ids.map((e) => e.toString()).toList();
  }

  Future<({List<SeatEntity> seats, int expiresAt, int lockTtlSeconds})>
  findAndLockAdjacent({
    required String standId,
    required int count,
    required String userId,
    String? matchId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/seats/find-adjacent',
      body: {
        if (matchId != null) 'matchId': matchId,
        'standId': standId,
        'count': count,
        'userId': userId,
      },
    );
    return _parseLockResult(json);
  }

  Future<PromoQuote> validatePromo({
    required String code,
    required int subtotalIdr,
  }) async {
    final json = await _requestJson(
      'POST',
      '/promo/validate',
      body: {'code': code.trim().toUpperCase(), 'subtotalIdr': subtotalIdr},
    );
    return PromoQuote.fromJson(json['promo'] as Map<String, dynamic>);
  }

  Future<OrderTicketEntity> checkout({
    String? matchId,
    required List<String> seatIds,
    required String userId,
    String? customerName,
    String? customerIdentityNumber,
    String? customerPhoneOrEmail,
    PaymentMethod paymentMethod = PaymentMethod.qris,
    String? promoCode,
    bool autoConfirm = false,
    List<Map<String, dynamic>>? addOns,
  }) async {
    final json = await _requestJson(
      'POST',
      '/checkout',
      body: {
        if (matchId != null) 'matchId': matchId,
        'seatIds': seatIds,
        'userId': userId,
        if (customerName != null && customerName.trim().isNotEmpty)
          'customerName': customerName.trim(),
        if (customerIdentityNumber != null &&
            customerIdentityNumber.trim().isNotEmpty)
          'customerIdentityNumber': customerIdentityNumber.trim(),
        if (customerPhoneOrEmail != null &&
            customerPhoneOrEmail.trim().isNotEmpty)
          'customerPhoneOrEmail': customerPhoneOrEmail.trim(),
        'paymentMethod': paymentMethod.apiValue,
        if (promoCode != null && promoCode.trim().isNotEmpty)
          'promoCode': promoCode.trim().toUpperCase(),
        'autoConfirm': autoConfirm,
        if (addOns != null && addOns.isNotEmpty) 'addOns': addOns,
      },
    );
    return OrderTicketEntity.fromJson(json['order'] as Map<String, dynamic>);
  }

  Future<OrderTicketEntity> refundPaidOrder({
    required String bookingCode,
    required String userId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/orders/${Uri.encodeComponent(bookingCode)}/refund',
      body: {'userId': userId},
    );
    return OrderTicketEntity.fromJson(json['order'] as Map<String, dynamic>);
  }

  Future<OrderTicketEntity> transferOrderHolder({
    required String bookingCode,
    required String userId,
    required String newCustomerName,
    required String newIdentityNumber,
    required String newPhoneOrEmail,
  }) async {
    final json = await _requestJson(
      'POST',
      '/orders/${Uri.encodeComponent(bookingCode)}/transfer',
      body: {
        'userId': userId,
        'newCustomerName': newCustomerName.trim(),
        'newIdentityNumber': newIdentityNumber.trim(),
        'newPhoneOrEmail': newPhoneOrEmail.trim(),
      },
    );
    return OrderTicketEntity.fromJson(json['order'] as Map<String, dynamic>);
  }

  Future<OrderTicketEntity> confirmOrderPayment({
    required String bookingCode,
    required String userId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/orders/${Uri.encodeComponent(bookingCode)}/confirm-payment',
      body: {'userId': userId},
    );
    return OrderTicketEntity.fromJson(json['order'] as Map<String, dynamic>);
  }

  Future<OrderTicketEntity> cancelPendingOrder({
    required String bookingCode,
    required String userId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/orders/${Uri.encodeComponent(bookingCode)}/cancel',
      body: {'userId': userId},
    );
    return OrderTicketEntity.fromJson(json['order'] as Map<String, dynamic>);
  }

  Future<List<OrderTicketEntity>> fetchOrders({required String userId}) async {
    final json = await _requestJson(
      'GET',
      '/orders',
      query: {'userId': userId},
    );
    final rawOrders = json['orders'] as List<dynamic>? ?? const [];
    return rawOrders
        .map((e) => OrderTicketEntity.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<GateVerificationResult> verifyQrCheckIn(
    String codeOrPayload, {
    bool dryRun = false,
  }) async {
    final json = await _requestJson(
      'POST',
      '/orders/verify-qr',
      body: {'codeOrPayload': codeOrPayload.trim(), 'dryRun': dryRun},
    );
    return GateVerificationResult.fromJson(json);
  }

  Future<CrowdSimulatorStatus> getCrowdSimulatorStatus() async {
    final json = await _requestJson('GET', '/simulator/status');
    return CrowdSimulatorStatus.fromJson(
      json['simulator'] as Map<String, dynamic>,
    );
  }

  Future<CrowdSimulatorStatus> startCrowdSimulator({
    String? matchId,
    int intervalMs = 1800,
  }) async {
    final json = await _requestJson(
      'POST',
      '/simulator/start',
      body: {if (matchId != null) 'matchId': matchId, 'intervalMs': intervalMs},
    );
    return CrowdSimulatorStatus.fromJson(
      json['simulator'] as Map<String, dynamic>,
    );
  }

  Future<CrowdSimulatorStatus> stopCrowdSimulator() async {
    final json = await _requestJson('POST', '/simulator/stop');
    return CrowdSimulatorStatus.fromJson(
      json['simulator'] as Map<String, dynamic>,
    );
  }

  Future<({CrowdSimulatorStatus status, int lockedCount})> triggerCrowdBurst({
    String? matchId,
    int count = 4,
  }) async {
    final json = await _requestJson(
      'POST',
      '/simulator/burst',
      body: {if (matchId != null) 'matchId': matchId, 'count': count},
    );
    return (
      status: CrowdSimulatorStatus.fromJson(
        json['status'] as Map<String, dynamic>,
      ),
      lockedCount: (json['lockedCount'] as num?)?.toInt() ?? 0,
    );
  }

  Future<WsClientHandle> connectWebSocket({
    required void Function() onOpen,
    required void Function(Map<String, dynamic> event) onEvent,
    required void Function(Object error) onError,
    required void Function() onDone,
  }) {
    return platformConnectWebSocket(
      Uri.parse(wsUrl),
      onOpen: onOpen,
      onMessage: (rawMessage) {
        try {
          final decoded = jsonDecode(rawMessage);
          if (decoded is Map<String, dynamic>) {
            onEvent(decoded);
          }
        } catch (_) {
          // Ignore malformed payloads from external proxies.
        }
      },
      onError: onError,
      onDone: onDone,
    );
  }

  ({List<SeatEntity> seats, int expiresAt, int lockTtlSeconds})
  _parseLockResult(Map<String, dynamic> json) {
    final rawSeats = json['seats'] as List<dynamic>? ?? const [];
    return (
      seats: rawSeats
          .map((e) => SeatEntity.fromJson(e as Map<String, dynamic>))
          .toList(),
      expiresAt: (json['expiresAt'] as num).toInt(),
      lockTtlSeconds: (json['lockTtlSeconds'] as num?)?.toInt() ?? 600,
    );
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final base = Uri.parse('$apiBaseUrl$path');
    final uri = query == null ? base : base.replace(queryParameters: query);
    final res = await platformHttpRequest(
      method: method,
      uri: uri,
      headers: body == null ? null : const {'Content-Type': 'application/json'},
      body: body == null ? null : jsonEncode(body),
    );

    Map<String, dynamic>? parsed;
    if (res.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          parsed = decoded;
        }
      } catch (_) {}
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      final errMsg =
          parsed?['error'] as String? ??
          'Permintaan gagal (${res.statusCode}).';
      throw ApiException(res.statusCode, errMsg);
    }

    if (parsed == null) {
      throw ApiException(res.statusCode, 'Respons JSON server tidak valid.');
    }
    return parsed;
  }
}
