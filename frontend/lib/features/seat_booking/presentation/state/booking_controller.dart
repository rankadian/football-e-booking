import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../data/mock_stadium_data.dart';
import '../../data/realtime_transport.dart';
import '../../data/session_storage.dart';
import '../../data/stadium_api_client.dart';
import '../../domain/entities/stadium_models.dart';

enum BackendConnectionStatus { connecting, connected, offline }

class BookingController extends ChangeNotifier {
  static const int maxSelectableSeats = 4;
  static const int lockDurationSeconds = 600; // 10 minutes Redis-style TTL
  static const int pendingPaymentWindowSeconds =
      300; // 5 minutes payment window
  static const String defaultSessionStorageKey = 'stadium_gbk_session_v1';

  final StadiumApiClient _apiClient;
  final bool enablePersistence;
  final String sessionStorageKey;
  String _userId;
  bool _sessionRestored = false;

  List<MatchInfo> _matches = MockStadiumData.matches;
  MatchInfo _match = MockStadiumData.featuredMatch;
  // Default opening stadium (GBK Senayan)
  String? _selectedVenueId = MockStadiumData.featuredMatch.stadiumId;
  List<StadiumStand> _stands = MockStadiumData.stands;

  final Map<String, Map<String, List<SeatEntity>>> _seatsByMatch = {};
  late Map<String, List<SeatEntity>> _seatsByStand;
  late StadiumStand _selectedStand;
  final List<SeatEntity> _selectedSeats = [];
  SeatEntity? _focusedSeatForPov;
  final List<OrderTicketEntity> _myOrders = [];

  BackendConnectionStatus _connectionStatus =
      BackendConnectionStatus.connecting;
  bool _backendReachable = false;
  bool _wsConnected = false;
  bool _isCheckingOut = false;
  int _serverLockTtlSeconds = lockDurationSeconds;
  WsClientHandle? _wsHandle;
  Timer? _wsReconnectTimer;
  bool _disposed = false;

  Timer? _lockTimer;
  int _remainingLockSeconds = 0;

  PromoQuote? _appliedPromo;
  final Map<String, int> _selectedAddOns = {};
  SeatRecommendationPreset? _activePreset;
  String? _recommendationNote;
  SeatEntity? _compareCandidateSeat;
  StadiumStand? _compareCandidateStand;
  SavedBuyerProfile? _savedBuyerProfile;

  bool _isCrowdSimRunning = false;
  int _simulatedEventsCount = 0;
  String? _lastSimulatorActivity;
  Timer? _simTimer;
  final List<Timer> _simBurstTimers = [];
  int _simSeq = 0;
  final List<({String standId, String seatId, String userId})> _localSimLocks =
      [];

  void Function(String message)? onRemoteNotice;

  BookingController({
    StadiumApiClient? apiClient,
    bool autoConnect = true,
    String? userId,
    this.enablePersistence = true,
    this.sessionStorageKey = defaultSessionStorageKey,
  }) : _apiClient = apiClient ?? StadiumApiClient(),
       _userId = userId ?? _generateSessionUserId() {
    _seatsByStand = _obtainLocalSeats(_match.id);
    _selectedStand = _stands.first;
    _focusedSeatForPov = _findFirstAvailableSeat(_selectedStand.id);
    if (autoConnect) {
      scheduleMicrotask(syncWithBackend);
    } else {
      _connectionStatus = BackendConnectionStatus.offline;
      if (enablePersistence) {
        scheduleMicrotask(restoreLocalSession);
      }
    }
  }

  String get userId => _userId;

  Future<void> restoreLocalSession() async {
    if (!enablePersistence || _sessionRestored || _disposed) return;
    _sessionRestored = true;
    try {
      final raw = await loadSessionData(sessionStorageKey);
      if (_disposed || raw == null || raw.trim().isEmpty) return;

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;

      final savedUserId = decoded['userId'] as String?;
      if (savedUserId != null && savedUserId.trim().isNotEmpty) {
        _userId = savedUserId.trim();
      }

      final rawProfile = decoded['savedBuyerProfile'];
      if (rawProfile is Map<String, dynamic>) {
        final profile = SavedBuyerProfile.fromJson(rawProfile);
        if (profile.name.isNotEmpty) {
          _savedBuyerProfile = profile;
        }
      }

      final rawOrders = decoded['orders'] as List<dynamic>? ?? const [];
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final restored = <OrderTicketEntity>[];
      for (final item in rawOrders) {
        if (item is! Map<String, dynamic>) continue;
        var order = OrderTicketEntity.fromJson(item);
        if (order.isPendingPayment &&
            order.paymentDeadlineAtMs != null &&
            order.paymentDeadlineAtMs! <= nowMs) {
          order = order.copyWithPayment(
            paymentStatus: OrderPaymentStatus.expired,
          );
        }
        restored.add(order);
        if (order.isPaid) {
          _applyOrderSeatStatus(order, SeatStatus.sold);
        } else if (order.isPendingPayment) {
          _applyOrderSeatStatus(order, SeatStatus.reserved);
        }
      }
      _mergeOrders(restored);
      _focusedSeatForPov = _resolveFocusedSeat(_selectedStand.id);
      if (!_disposed) notifyListeners();
    } catch (_) {
      // Ignore corrupt local snapshot gracefully.
    }
  }

  Future<void> _persistLocalSession() async {
    if (!enablePersistence || _disposed) return;
    try {
      final payload = <String, dynamic>{
        'userId': _userId,
        if (_savedBuyerProfile != null)
          'savedBuyerProfile': _savedBuyerProfile!.toJson(),
        'orders': _myOrders.map((o) => o.toJson()).toList(),
      };
      await saveSessionData(sessionStorageKey, jsonEncode(payload));
    } catch (_) {}
  }

  void _applyOrderSeatStatus(OrderTicketEntity order, SeatStatus targetStatus) {
    final seatsByStand = _obtainLocalSeats(order.match.id);
    for (final booked in order.seats) {
      final list = seatsByStand[booked.standId];
      if (list == null) continue;
      final idx = list.indexWhere((s) => s.id == booked.id);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(status: targetStatus);
      }
    }
  }

  Map<String, List<SeatEntity>> _obtainLocalSeats(String matchId) {
    return _seatsByMatch.putIfAbsent(
      matchId,
      () => MockStadiumData.generateAllSeatsForMatch(matchId),
    );
  }

  static String _generateSessionUserId() {
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = math.Random().nextInt(9999).toString().padLeft(4, '0');
    return 'usr-$ts-$rand';
  }

  List<MatchInfo> get matches => List.unmodifiable(_matches);
  MatchInfo get match => _match;
  String? get selectedVenueId => _selectedVenueId;
  List<StadiumVenueInfo> get venues => MockStadiumData.venues;
  List<MatchInfo> get venueFilteredMatches {
    if (_selectedVenueId == null) return List.unmodifiable(_matches);
    final list = _matches
        .where((m) => m.stadiumId == _selectedVenueId)
        .toList();
    return list.isEmpty ? List.unmodifiable(_matches) : list;
  }

  List<StadiumStand> get stands => List.unmodifiable(_stands);
  List<OrderTicketEntity> get myOrders => List.unmodifiable(_myOrders);
  int get myOrdersCount => _myOrders.length;
  SavedBuyerProfile? get savedBuyerProfile => _savedBuyerProfile;
  StadiumStand get selectedStand => _selectedStand;
  List<SeatEntity> get currentStandSeats =>
      _seatsByStand[_selectedStand.id] ?? const [];
  List<SeatEntity> get selectedSeats => List.unmodifiable(_selectedSeats);
  SeatEntity? get focusedSeatForPov => _focusedSeatForPov;
  int get remainingLockSeconds => _remainingLockSeconds;
  bool get hasActiveLock =>
      _selectedSeats.isNotEmpty && _remainingLockSeconds > 0;
  BackendConnectionStatus get connectionStatus => _connectionStatus;
  bool get isBackendOnline => _backendReachable;
  bool get isRealtimeConnected => _backendReachable && _wsConnected;
  bool get isCheckingOut => _isCheckingOut;
  bool get isCrowdSimulatorRunning => _isCrowdSimRunning;
  int get simulatedEventsCount => _simulatedEventsCount;
  String? get lastSimulatorActivity => _lastSimulatorActivity;

  int get subtotalPriceIdr =>
      _selectedSeats.fold(0, (sum, seat) => sum + seat.priceIdr);

  int get serviceFeeIdr => BookingPricing.serviceFeeFor(subtotalPriceIdr);

  Map<String, int> get selectedAddOns => Map.unmodifiable(_selectedAddOns);

  int addOnQuantity(String addOnId) => _selectedAddOns[addOnId] ?? 0;

  List<OrderAddOnSelection> get selectedAddOnSelections {
    final result = <OrderAddOnSelection>[];
    for (final item in MatchdayAddOnCatalog.items) {
      final qty = _selectedAddOns[item.id] ?? 0;
      if (qty > 0) {
        result.add(
          OrderAddOnSelection(
            id: item.id,
            name: item.name,
            priceIdr: item.priceIdr,
            quantity: qty,
          ),
        );
      }
    }
    return result;
  }

  int get addOnsTotalIdr =>
      selectedAddOnSelections.fold(0, (sum, item) => sum + item.lineTotalIdr);

  void incrementAddOn(String addOnId) {
    if (MatchdayAddOnCatalog.byId(addOnId) == null) return;
    final current = _selectedAddOns[addOnId] ?? 0;
    if (current >= 10) return;
    _selectedAddOns[addOnId] = current + 1;
    notifyListeners();
  }

  void decrementAddOn(String addOnId) {
    final current = _selectedAddOns[addOnId] ?? 0;
    if (current <= 0) return;
    if (current == 1) {
      _selectedAddOns.remove(addOnId);
    } else {
      _selectedAddOns[addOnId] = current - 1;
    }
    notifyListeners();
  }

  void clearAddOns() {
    if (_selectedAddOns.isEmpty) return;
    _selectedAddOns.clear();
    notifyListeners();
  }

  PromoQuote? get appliedPromo => _appliedPromo;

  int get discountIdr {
    final promo = _appliedPromo;
    if (promo == null || subtotalPriceIdr <= 0) return 0;
    final eval = BookingPricing.evaluate(
      subtotalIdr: subtotalPriceIdr,
      promoCode: promo.code,
    );
    return eval.error == null ? eval.discountIdr : 0;
  }

  String? get activePromoCode => discountIdr > 0 ? _appliedPromo?.code : null;

  int get totalPriceIdr => math.max(
    0,
    subtotalPriceIdr + serviceFeeIdr + addOnsTotalIdr - discountIdr,
  );

  SeatRecommendationPreset? get activeRecommendationPreset => _activePreset;
  String? get recommendationNote => _recommendationNote;
  SeatEntity? get compareCandidateSeat => _compareCandidateSeat;
  StadiumStand? get compareCandidateStand => _compareCandidateStand;

  List<SeatEntity> seatsForStandId(String standId) =>
      List.unmodifiable(_seatsByStand[standId] ?? const []);

  Future<String?> applyPromoCode(String rawCode) async {
    final clean = rawCode.trim().toUpperCase();
    if (clean.isEmpty) {
      return 'Masukkan kode promo terlebih dahulu.';
    }

    if (_backendReachable) {
      try {
        final quote = await _apiClient.validatePromo(
          code: clean,
          subtotalIdr: subtotalPriceIdr,
        );
        if (_disposed) return null;
        _appliedPromo = quote;
        notifyListeners();
        return null;
      } on ApiException catch (e) {
        return e.message;
      } catch (_) {
        // Fallback to local rules if connection fluctuates.
      }
    }

    final eval = BookingPricing.evaluate(
      subtotalIdr: subtotalPriceIdr,
      promoCode: clean,
    );
    if (eval.error != null) return eval.error;
    _appliedPromo = eval.quote;
    notifyListeners();
    return null;
  }

  void clearPromoCode() {
    if (_appliedPromo == null) return;
    _appliedPromo = null;
    notifyListeners();
  }

  ({StadiumStand stand, SeatEntity seat, String reason})? findRecommendedSeat(
    SeatRecommendationPreset preset,
  ) {
    final candidateStands = preset == SeatRecommendationPreset.bestBudget
        ? (List<StadiumStand>.from(_stands)
            ..sort((a, b) => a.priceIdr.compareTo(b.priceIdr)))
        : [_selectedStand, ..._stands.where((s) => s.id != _selectedStand.id)];

    for (final st in candidateStands) {
      final list = _seatsByStand[st.id] ?? const [];
      final available = list
          .where(
            (s) =>
                s.status == SeatStatus.available &&
                (preset != SeatRecommendationPreset.accessible ||
                    s.isAccessible),
          )
          .toList();
      if (available.isEmpty) continue;

      final midCol = (st.seatsPerRow - 1) / 2.0;
      double score(SeatEntity s) {
        final colDist = (s.colIndex - midCol).abs();
        return switch (preset) {
          SeatRecommendationPreset.closestPitch => s.rowIndex * 10.0 + colDist,
          SeatRecommendationPreset.centerLine =>
            colDist * 10.0 + (s.rowIndex - 1.5).abs() * 2.5,
          SeatRecommendationPreset.upperPanorama =>
            (s.rowIndex >= 4 ? 0.0 : 50.0) +
                (s.rowIndex - 5.0).abs() * 6.0 +
                colDist * 2.0,
          SeatRecommendationPreset.bestBudget =>
            st.priceIdr / 100000.0 + s.rowIndex * 1.5 + colDist,
          SeatRecommendationPreset.accessible => s.rowIndex * 10.0 + colDist,
        };
      }

      available.sort((a, b) => score(a).compareTo(score(b)));
      final best = available.first;
      final reason = switch (preset) {
        SeatRecommendationPreset.closestPitch =>
          '${st.shortCode} ${best.displayCode} • Baris terdepan dekat rumput',
        SeatRecommendationPreset.centerLine =>
          '${st.shortCode} ${best.displayCode} • Sudut simetris garis tengah',
        SeatRecommendationPreset.upperPanorama =>
          '${st.shortCode} ${best.displayCode} • Elevasi atas panorama penuh',
        SeatRecommendationPreset.bestBudget =>
          '${st.shortCode} ${best.displayCode} • Harga paling hemat tersedia',
        SeatRecommendationPreset.accessible =>
          '${st.shortCode} ${best.displayCode} • Baris A akses jalur landai & lift',
      };
      return (stand: st, seat: best, reason: reason);
    }
    return null;
  }

  SeatEntity? applySmartRecommendation(
    SeatRecommendationPreset preset, {
    bool selectSeat = false,
  }) {
    final rec = findRecommendedSeat(preset);
    if (rec == null) return null;

    final standChanged = _selectedStand.id != rec.stand.id;
    _selectedStand = rec.stand;
    _focusedSeatForPov = rec.seat;
    _activePreset = preset;
    _recommendationNote = rec.reason;

    if (selectSeat && rec.seat.status == SeatStatus.available) {
      toggleSeatSelection(rec.seat);
    } else {
      notifyListeners();
    }

    if (standChanged && _backendReachable) {
      unawaited(refreshStandSeats(rec.stand.id));
    }
    return _focusedSeatForPov ?? rec.seat;
  }

  void pinSeatForCompare(SeatEntity seat, StadiumStand stand) {
    _compareCandidateSeat = seat;
    _compareCandidateStand = stand;
    notifyListeners();
  }

  ({
    StadiumStand standA,
    SeatEntity seatA,
    StadiumStand standB,
    SeatEntity seatB,
  })?
  resolvePovComparisonPair({StadiumStand? standA, SeatEntity? seatA}) {
    final primaryStand = standA ?? _selectedStand;
    final primarySeat =
        seatA ?? _focusedSeatForPov ?? _findBestFocusSeat(primaryStand.id);
    if (primarySeat == null) return null;

    StadiumStand? secondaryStand = _compareCandidateStand;
    SeatEntity? secondarySeat = _compareCandidateSeat;

    if (secondarySeat == null || secondarySeat.id == primarySeat.id) {
      for (final s in _selectedSeats) {
        if (s.id != primarySeat.id) {
          secondarySeat = s;
          secondaryStand = standById(s.standId);
          break;
        }
      }
    }

    if (secondarySeat == null || secondarySeat.id == primarySeat.id) {
      // Pick an insightful contrast seat (different stand/tier) for immediate comparison
      final altStand = _stands.firstWhere(
        (s) => s.id != primaryStand.id && availableCountForStand(s.id) > 0,
        orElse: () => primaryStand,
      );
      final altSeats = _seatsByStand[altStand.id] ?? const [];
      final targetUpper = primarySeat.rowIndex < 4;
      final candidate = altSeats.where((s) => s.id != primarySeat.id).toList()
        ..sort((a, b) {
          final da = (a.rowIndex >= 4) == targetUpper ? 0 : 20;
          final db = (b.rowIndex >= 4) == targetUpper ? 0 : 20;
          return (da + (a.colIndex - altStand.seatsPerRow ~/ 2).abs())
              .compareTo(db + (b.colIndex - altStand.seatsPerRow ~/ 2).abs());
        });
      if (candidate.isNotEmpty) {
        secondaryStand = altStand;
        secondarySeat = candidate.first;
      }
    }

    if (secondaryStand == null || secondarySeat == null) return null;
    return (
      standA: primaryStand,
      seatA: primarySeat,
      standB: secondaryStand,
      seatB: secondarySeat,
    );
  }

  Future<void> selectVenue(String? stadiumId) async {
    if (_disposed) return;
    _selectedVenueId = stadiumId;
    if (stadiumId != null) {
      MatchInfo? venueMatch;
      for (final m in _matches) {
        if (m.stadiumId == stadiumId) {
          venueMatch = m;
          break;
        }
      }
      if (venueMatch != null) {
        await selectMatch(venueMatch);
        return;
      }
    }
    notifyListeners();
  }

  Future<void> selectMatch(MatchInfo targetMatch) async {
    if (_disposed) return;
    if (_match.id != targetMatch.id) {
      if (_isCrowdSimRunning) {
        await stopCrowdSimulator();
      }
      if (_selectedSeats.isNotEmpty) {
        clearSelection();
      }
      _selectedAddOns.clear();
    }
    _match = targetMatch;
    _selectedVenueId = targetMatch.stadiumId;
    _stands = MockStadiumData.standsForMatch(targetMatch.id);
    _selectedStand = _stands.firstWhere(
      (s) => s.id == _selectedStand.id,
      orElse: () => _stands.first,
    );
    _seatsByStand = _obtainLocalSeats(targetMatch.id);
    _focusedSeatForPov = _resolveFocusedSeat(_selectedStand.id);
    notifyListeners();

    if (_backendReachable) {
      await _loadActiveMatchDataFromBackend();
    }
  }

  Future<void> _loadActiveMatchDataFromBackend() async {
    try {
      final overview = await _apiClient.fetchMatchOverview(matchId: _match.id);
      if (_disposed) return;

      _match = overview.match;
      if (overview.stands.isNotEmpty) {
        _stands = overview.stands;
        _selectedStand = _stands.firstWhere(
          (s) => s.id == _selectedStand.id,
          orElse: () => _stands.first,
        );
      }

      final entries = await Future.wait(
        _stands.map((stand) async {
          final seats = await _apiClient.fetchStandSeats(
            stand.id,
            userId: userId,
            matchId: _match.id,
          );
          return MapEntry(stand.id, seats);
        }),
      );
      if (_disposed) return;

      _seatsByStand = {for (final entry in entries) entry.key: entry.value};
      _seatsByMatch[_match.id] = _seatsByStand;
      _rebuildSelectedSeatsFromStandMap();
      _focusedSeatForPov = _resolveFocusedSeat(_selectedStand.id);
      notifyListeners();
    } catch (_) {
      // Preserve offline/cached match seats on transient failure.
    }
  }

  Future<void> syncWithBackend() async {
    if (_disposed) return;
    await restoreLocalSession();
    if (_disposed) return;
    _wsReconnectTimer?.cancel();
    _connectionStatus = BackendConnectionStatus.connecting;
    notifyListeners();

    try {
      // Probe primary overview first so unreachable/mocked offline HTTP responses
      // fail fast without leaving unawaited sibling futures throwing async errors.
      final overview = await _apiClient.fetchMatchOverview(matchId: _match.id);
      if (_disposed) return;

      final matchesFuture = _apiClient.fetchMatches().catchError(
        (_) => const <MatchInfo>[],
      );
      final ordersFuture = _apiClient
          .fetchOrders(userId: userId)
          .catchError((_) => const <OrderTicketEntity>[]);

      final matchesList = await matchesFuture;
      if (_disposed) return;

      if (matchesList.isNotEmpty) {
        _matches = matchesList;
      }
      _match = overview.match;
      if (overview.stands.isNotEmpty) {
        _stands = overview.stands;
        _selectedStand = _stands.firstWhere(
          (s) => s.id == _selectedStand.id,
          orElse: () => _stands.first,
        );
      }

      final entries = await Future.wait(
        _stands.map((stand) async {
          final seats = await _apiClient.fetchStandSeats(
            stand.id,
            userId: userId,
            matchId: _match.id,
          );
          return MapEntry(stand.id, seats);
        }),
      );
      final remoteOrders = await ordersFuture;
      if (_disposed) return;

      _seatsByStand = {for (final entry in entries) entry.key: entry.value};
      _seatsByMatch[_match.id] = _seatsByStand;
      _mergeOrders(remoteOrders);
      _rebuildSelectedSeatsFromStandMap();
      _focusedSeatForPov = _resolveFocusedSeat(_selectedStand.id);
      _backendReachable = true;
      unawaited(_persistLocalSession());

      await _connectWebSocket();
      if (!_disposed) {
        _connectionStatus = _wsConnected
            ? BackendConnectionStatus.connected
            : BackendConnectionStatus.offline;
        notifyListeners();
      }
    } catch (_) {
      if (_disposed) return;
      _backendReachable = false;
      _wsConnected = false;
      _connectionStatus = BackendConnectionStatus.offline;
      notifyListeners();
    }
  }

  Future<void> refreshStandSeats(String standId) async {
    if (_disposed || !_backendReachable) return;
    try {
      final seats = await _apiClient.fetchStandSeats(
        standId,
        userId: userId,
        matchId: _match.id,
      );
      if (_disposed) return;
      _seatsByStand[standId] = seats;
      _seatsByMatch[_match.id] = _seatsByStand;
      _rebuildSelectedSeatsFromStandMap();
      if (_selectedStand.id == standId) {
        _focusedSeatForPov = _resolveFocusedSeat(standId);
      }
      notifyListeners();
    } catch (_) {
      // Preserve current state if transient refresh fails.
    }
  }

  Future<void> _connectWebSocket() async {
    if (_disposed) return;
    _wsHandle?.close();
    _wsHandle = null;

    try {
      _wsHandle = await _apiClient.connectWebSocket(
        onOpen: () {
          if (_disposed) return;
          _wsConnected = true;
          _connectionStatus = BackendConnectionStatus.connected;
          notifyListeners();
        },
        onEvent: handleWsEvent,
        onError: (_) {
          if (_disposed) return;
          _wsConnected = false;
          _connectionStatus = BackendConnectionStatus.offline;
          notifyListeners();
        },
        onDone: () {
          if (_disposed) return;
          _wsConnected = false;
          _wsHandle = null;
          _connectionStatus = BackendConnectionStatus.offline;
          notifyListeners();
          _scheduleWsReconnect();
        },
      );
    } catch (_) {
      if (_disposed) return;
      _wsConnected = false;
      _connectionStatus = BackendConnectionStatus.offline;
      notifyListeners();
      if (_backendReachable) {
        _scheduleWsReconnect();
      }
    }
  }

  void _scheduleWsReconnect() {
    if (_disposed || !_backendReachable) return;
    _wsReconnectTimer?.cancel();
    _wsReconnectTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed && _backendReachable && !_wsConnected) {
        unawaited(_connectWebSocket());
      }
    });
  }

  void handleWsEvent(Map<String, dynamic> event) {
    if (_disposed) return;
    final type = event['type'] as String?;
    final payload = event['payload'] as Map<String, dynamic>?;

    switch (type) {
      case 'CONNECTED':
        _wsConnected = true;
        _connectionStatus = BackendConnectionStatus.connected;
        final ttl = (event['lockTtlSeconds'] as num?)?.toInt();
        if (ttl != null && ttl > 0) {
          _serverLockTtlSeconds = ttl;
        }
        notifyListeners();
        return;

      case 'SEAT_LOCKED':
        if (payload == null) return;
        final eventMatchId = payload['matchId'] as String?;
        if (eventMatchId != null && eventMatchId != _match.id) return;
        final standId = payload['standId'] as String?;
        final lockOwner = payload['userId'] as String?;
        final expiresAt = (payload['expiresAt'] as num?)?.toInt();
        final seatIds = (payload['seatIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toSet();
        if (standId == null || seatIds.isEmpty) return;

        final isOwn = lockOwner == userId;
        _applyRemoteSeatStatus(
          standId: standId,
          seatIds: seatIds,
          newStatus: isOwn ? SeatStatus.selected : SeatStatus.reserved,
        );
        if (lockOwner != null && lockOwner.startsWith('sim-crowd-')) {
          _simulatedEventsCount++;
          final standLabel = standById(standId).shortCode;
          final seatCode = _findSeatDisplayCode(standId, seatIds.first);
          _lastSimulatorActivity =
              'Penonton lain mengunci $standLabel ${seatCode ?? seatIds.first}';
        }
        if (isOwn && expiresAt != null) {
          _syncTimerFromExpiresAt(expiresAt);
        }
        notifyListeners();
        return;

      case 'SEAT_UNLOCKED':
        if (payload == null) return;
        final eventMatchId = payload['matchId'] as String?;
        if (eventMatchId != null && eventMatchId != _match.id) return;
        final standId = payload['standId'] as String?;
        final reason = payload['reason'] as String?;
        final seatIds = (payload['seatIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toSet();
        if (standId == null || seatIds.isEmpty) return;

        final hadOwnSeat = _selectedSeats.any((s) => seatIds.contains(s.id));
        _applyRemoteSeatStatus(
          standId: standId,
          seatIds: seatIds,
          newStatus: SeatStatus.available,
        );
        if (hadOwnSeat && reason == 'expired') {
          onRemoteNotice?.call(
            'Waktu kunci kursi habis. Silakan pilih kursi kembali.',
          );
        }
        notifyListeners();
        return;

      case 'SEATS_SOLD':
        if (payload == null) return;
        final eventMatchId = payload['matchId'] as String?;
        if (eventMatchId != null && eventMatchId != _match.id) return;
        final standId = payload['standId'] as String?;
        final seatIds = (payload['seatIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toSet();
        if (standId == null || seatIds.isEmpty) return;

        _applyRemoteSeatStatus(
          standId: standId,
          seatIds: seatIds,
          newStatus: SeatStatus.sold,
        );
        notifyListeners();
        return;
    }
  }

  void _applyRemoteSeatStatus({
    required String standId,
    required Set<String> seatIds,
    required SeatStatus newStatus,
  }) {
    final list = _seatsByStand[standId];
    if (list == null) return;

    for (int i = 0; i < list.length; i++) {
      final seat = list[i];
      if (!seatIds.contains(seat.id)) continue;
      final updated = seat.copyWith(status: newStatus);
      list[i] = updated;

      if (_focusedSeatForPov?.id == updated.id) {
        _focusedSeatForPov = updated;
      }

      if (newStatus == SeatStatus.selected) {
        final selIdx = _selectedSeats.indexWhere((s) => s.id == updated.id);
        if (selIdx == -1) {
          _selectedSeats.add(updated);
        } else {
          _selectedSeats[selIdx] = updated;
        }
      } else {
        _selectedSeats.removeWhere((s) => s.id == updated.id);
      }
    }

    if (_selectedSeats.isEmpty) {
      _stopLockTimer();
    }
  }

  void _rebuildSelectedSeatsFromStandMap() {
    _selectedSeats.clear();
    for (final list in _seatsByStand.values) {
      for (final seat in list) {
        if (seat.status == SeatStatus.selected) {
          _selectedSeats.add(seat);
        }
      }
    }
    if (_selectedSeats.isNotEmpty) {
      if (_remainingLockSeconds <= 0) {
        _startOrResetLockTimer(seconds: _serverLockTtlSeconds);
      }
    } else {
      _stopLockTimer();
    }
  }

  SeatEntity? _resolveFocusedSeat(String standId) {
    final currentId = _focusedSeatForPov?.id;
    final list = _seatsByStand[standId] ?? const [];
    if (currentId != null) {
      for (final s in list) {
        if (s.id == currentId) return s;
      }
    }
    return _findBestFocusSeat(standId);
  }

  int availableCountForStand(String standId) {
    final list = _seatsByStand[standId] ?? const [];
    return list
        .where(
          (s) =>
              s.status == SeatStatus.available ||
              s.status == SeatStatus.selected,
        )
        .length;
  }

  StadiumStand standById(String standId) {
    return _stands.firstWhere(
      (s) => s.id == standId,
      orElse: () => _selectedStand,
    );
  }

  void selectStand(StadiumStand stand) {
    if (_selectedStand.id == stand.id) return;
    _selectedStand = stand;
    _focusedSeatForPov = _findBestFocusSeat(stand.id);
    notifyListeners();
    if (_backendReachable) {
      unawaited(refreshStandSeats(stand.id));
    }
  }

  void setFocusedSeat(SeatEntity seat) {
    _focusedSeatForPov = seat;
    notifyListeners();
  }

  /// Toggles seat selection optimistically and syncs lock/unlock to backend.
  String? toggleSeatSelection(SeatEntity seat) {
    if (seat.status == SeatStatus.sold) {
      _focusedSeatForPov = seat;
      notifyListeners();
      return 'Kursi ${seat.displayCode} sudah terjual.';
    }
    if (seat.status == SeatStatus.reserved) {
      _focusedSeatForPov = seat;
      notifyListeners();
      return 'Kursi ${seat.displayCode} sedang dikunci pengguna lain.';
    }

    _focusedSeatForPov = seat;
    final list = _seatsByStand[seat.standId];
    if (list == null) return null;

    final idx = list.indexWhere((s) => s.id == seat.id);
    if (idx == -1) return null;

    if (seat.status == SeatStatus.selected) {
      final updated = seat.copyWith(status: SeatStatus.available);
      list[idx] = updated;
      _selectedSeats.removeWhere((s) => s.id == seat.id);
      _focusedSeatForPov = updated;
      if (_selectedSeats.isEmpty) {
        _stopLockTimer();
      }
      notifyListeners();
      if (_backendReachable) {
        unawaited(_syncUnlockSeats([seat.id]));
      }
      return null;
    }

    if (_selectedSeats.length >= maxSelectableSeats) {
      notifyListeners();
      return 'Maksimal $maxSelectableSeats kursi per transaksi.';
    }

    final updated = seat.copyWith(status: SeatStatus.selected);
    list[idx] = updated;
    _selectedSeats.add(updated);
    _focusedSeatForPov = updated;
    _startOrResetLockTimer(seconds: _serverLockTtlSeconds);
    notifyListeners();
    if (_backendReachable) {
      unawaited(_syncLockSeat(updated));
    }
    return null;
  }

  Future<void> _syncLockSeat(SeatEntity seat) async {
    try {
      final res = await _apiClient.lockSeats(
        [seat.id],
        userId: userId,
        matchId: _match.id,
      );
      if (_disposed) return;
      _serverLockTtlSeconds = res.lockTtlSeconds;
      _syncTimerFromExpiresAt(res.expiresAt);
      notifyListeners();
    } on ApiException catch (e) {
      if (_disposed) return;
      _rollbackFailedSeatLock(seat.standId, seat.id);
      onRemoteNotice?.call(e.message);
      await refreshStandSeats(seat.standId);
    } catch (_) {
      // Ignore transient offline drop; user can resync from header badge.
    }
  }

  Future<void> _syncUnlockSeats(List<String> seatIds) async {
    if (seatIds.isEmpty) return;
    try {
      await _apiClient.unlockSeats(seatIds, userId: userId, matchId: _match.id);
    } catch (_) {
      // Server TTL will expire automatically if network dropped mid-unlock.
    }
  }

  void _rollbackFailedSeatLock(String standId, String seatId) {
    final list = _seatsByStand[standId];
    if (list != null) {
      final idx = list.indexWhere((s) => s.id == seatId);
      if (idx != -1 && list[idx].status == SeatStatus.selected) {
        list[idx] = list[idx].copyWith(status: SeatStatus.reserved);
      }
    }
    _selectedSeats.removeWhere((s) => s.id == seatId);
    if (_selectedSeats.isEmpty) {
      _stopLockTimer();
    }
    notifyListeners();
  }

  /// Automatically finds and selects [count] adjacent available seats in the current stand.
  String? selectAdjacentSeats(int count) {
    if (count < 1 || count > maxSelectableSeats) {
      return 'Jumlah kursi harus antara 1 hingga $maxSelectableSeats.';
    }

    final list = _seatsByStand[_selectedStand.id];
    if (list == null || list.isEmpty) {
      return 'Data kursi tidak tersedia.';
    }

    clearSelection();

    final byRow = <int, List<SeatEntity>>{};
    for (final s in list) {
      byRow.putIfAbsent(s.rowIndex, () => []).add(s);
    }

    final preferredRows = byRow.keys.toList()
      ..sort((a, b) {
        int score(int r) => switch (r) {
          2 => 0,
          3 => 1,
          1 => 2,
          4 => 3,
          0 => 4,
          _ => 4 + r,
        };
        return score(a).compareTo(score(b));
      });

    List<SeatEntity>? bestBlock;
    double bestCenterDistance = double.infinity;

    for (final r in preferredRows) {
      final rowSeats = List<SeatEntity>.from(byRow[r]!)
        ..sort((a, b) => a.colIndex.compareTo(b.colIndex));
      final rowMidCol = (rowSeats.length - 1) / 2.0;

      for (int i = 0; i <= rowSeats.length - count; i++) {
        final slice = rowSeats.sublist(i, i + count);
        final allAvailable = slice.every(
          (s) => s.status == SeatStatus.available,
        );
        if (!allAvailable) continue;

        final blockMid = (slice.first.colIndex + slice.last.colIndex) / 2.0;
        final dist = (blockMid - rowMidCol).abs();
        if (dist < bestCenterDistance) {
          bestCenterDistance = dist;
          bestBlock = slice;
        }
      }
      if (bestBlock != null) break;
    }

    if (bestBlock == null) {
      notifyListeners();
      return 'Tidak ada $count kursi berdampingan tersedia di ${_selectedStand.shortCode}.';
    }

    for (final seat in bestBlock) {
      final idx = list.indexWhere((s) => s.id == seat.id);
      if (idx != -1) {
        final updated = list[idx].copyWith(status: SeatStatus.selected);
        list[idx] = updated;
        _selectedSeats.add(updated);
      }
    }

    if (_selectedSeats.isNotEmpty) {
      _focusedSeatForPov = _selectedSeats.first;
      _startOrResetLockTimer(seconds: _serverLockTtlSeconds);
    }
    notifyListeners();

    if (_backendReachable) {
      final standId = _selectedStand.id;
      final selectedIds = _selectedSeats.map((s) => s.id).toList();
      unawaited(_syncLockMultiple(standId, selectedIds));
    }
    return null;
  }

  Future<void> _syncLockMultiple(String standId, List<String> seatIds) async {
    try {
      final res = await _apiClient.lockSeats(
        seatIds,
        userId: userId,
        matchId: _match.id,
      );
      if (_disposed) return;
      _serverLockTtlSeconds = res.lockTtlSeconds;
      _syncTimerFromExpiresAt(res.expiresAt);
      notifyListeners();
    } on ApiException catch (e) {
      if (_disposed) return;
      onRemoteNotice?.call(e.message);
      await refreshStandSeats(standId);
    } catch (_) {}
  }

  /// Ensures a seat is selected (used from inside 3D POV modal CTA).
  String? selectSeatFromPov(SeatEntity seat) {
    if (seat.status == SeatStatus.selected) return null;
    return toggleSeatSelection(seat);
  }

  /// Finds an adjacent seat relative to [seat] in row/col order for live POV stepping.
  SeatEntity? findAdjacentSeat(SeatEntity seat, {int dRow = 0, int dCol = 0}) {
    final list = _seatsByStand[seat.standId];
    if (list == null) return null;
    final targetRow = seat.rowIndex + dRow;
    final targetCol = seat.colIndex + dCol;
    for (final candidate in list) {
      if (candidate.rowIndex == targetRow && candidate.colIndex == targetCol) {
        return candidate;
      }
    }
    return null;
  }

  /// Confirms booking locally (offline fallback & unit test compatibility).
  List<SeatEntity> confirmCheckout() {
    final booked = List<SeatEntity>.from(_selectedSeats);
    for (final seat in booked) {
      final list = _seatsByStand[seat.standId];
      if (list == null) continue;
      final idx = list.indexWhere((s) => s.id == seat.id);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(status: SeatStatus.sold);
      }
    }
    _selectedSeats.clear();
    _stopLockTimer();
    _focusedSeatForPov = _findFirstAvailableSeat(_selectedStand.id);
    notifyListeners();
    return booked;
  }

  void _mergeOrders(List<OrderTicketEntity> remoteOrders) {
    final existingCodes = _myOrders.map((o) => o.bookingCode).toSet();
    for (final order in remoteOrders) {
      if (!existingCodes.contains(order.bookingCode)) {
        _myOrders.add(order);
        existingCodes.add(order.bookingCode);
      }
    }
  }

  void _recordOrder(OrderTicketEntity order) {
    final idx = _myOrders.indexWhere((o) => o.bookingCode == order.bookingCode);
    if (idx != -1) {
      _myOrders[idx] = order;
    } else {
      _myOrders.insert(0, order);
    }
  }

  void saveBuyerProfile({
    required String name,
    required String identityNumber,
    required String phoneOrEmail,
  }) {
    _savedBuyerProfile = SavedBuyerProfile(
      name: name.trim(),
      identityNumber: identityNumber.trim(),
      phoneOrEmail: phoneOrEmail.trim(),
    );
    notifyListeners();
  }

  void clearSavedBuyerProfile() {
    _savedBuyerProfile = null;
    notifyListeners();
  }

  Future<GateVerificationResult> verifyQrTicket(
    String codeOrPayload, {
    bool dryRun = false,
  }) async {
    final raw = codeOrPayload.trim();
    if (raw.isEmpty) {
      return const GateVerificationResult(
        valid: false,
        alreadyUsed: false,
        message: 'Masukkan kode booking atau payload QR terlebih dahulu.',
      );
    }

    if (_backendReachable) {
      try {
        final res = await _apiClient.verifyQrCheckIn(raw, dryRun: dryRun);
        if (res.order != null) {
          _recordOrder(res.order!);
          if (!_disposed) notifyListeners();
        }
        return res;
      } on ApiException catch (e) {
        return GateVerificationResult(
          valid: false,
          alreadyUsed: false,
          message: e.message,
        );
      } catch (_) {
        // Fallback to local verification when backend drops transiently.
      }
    }

    String bookingCode = raw.toUpperCase();
    String? qrSuffix;
    if (bookingCode.startsWith('TICKET:')) {
      final parts = raw.split(':');
      bookingCode = (parts.length > 1 ? parts[1] : '').trim().toUpperCase();
      qrSuffix = parts.skip(2).join(':').trim().toUpperCase();
    }

    OrderTicketEntity? matched;
    for (final order in _myOrders) {
      if (order.bookingCode.toUpperCase() == bookingCode) {
        matched = order;
        break;
      }
    }

    if (matched == null) {
      return GateVerificationResult(
        valid: false,
        alreadyUsed: false,
        message: 'Tiket "$bookingCode" tidak ditemukan atau QR tidak valid.',
      );
    }

    if (qrSuffix != null) {
      final expectedParts = matched.qrPayload.split(':');
      final expectedSuffix = expectedParts
          .skip(2)
          .join(':')
          .trim()
          .toUpperCase();
      if (qrSuffix.isEmpty ||
          (qrSuffix != expectedSuffix &&
              (matched.transferredAt != null ||
                  qrSuffix != matched.match.id.toUpperCase()))) {
        return GateVerificationResult(
          valid: false,
          alreadyUsed: false,
          message: 'Tanda tangan QR tidak cocok dengan E-Ticket resmi.',
          order: matched,
        );
      }
    }

    if (!matched.isPaid) {
      return GateVerificationResult(
        valid: false,
        alreadyUsed: false,
        message: matched.isRefunded
            ? 'DITOLAK: Tiket ${matched.bookingCode} sudah di-refund dan tidak berlaku.'
            : matched.isPendingPayment
            ? 'DITOLAK: Tiket ${matched.bookingCode} masih menunggu pembayaran.'
            : 'DITOLAK: Tiket ${matched.bookingCode} sudah kadaluwarsa.',
        order: matched,
      );
    }

    if (matched.isCheckedIn) {
      return GateVerificationResult(
        valid: false,
        alreadyUsed: true,
        message:
            'DITOLAK: Tiket ${matched.bookingCode} sudah dipakai check-in.',
        order: matched,
      );
    }

    final resultOrder = dryRun
        ? matched
        : matched.copyWithCheckIn(
            isCheckedIn: true,
            checkedInAt: DateTime.now().toIso8601String(),
          );
    if (!dryRun) {
      _recordOrder(resultOrder);
      unawaited(_persistLocalSession());
      if (!_disposed) notifyListeners();
    }

    return GateVerificationResult(
      valid: true,
      alreadyUsed: false,
      message: dryRun
          ? 'Tiket ${resultOrder.bookingCode} valid dan siap digunakan.'
          : 'Check-in berhasil! Gate dibuka untuk ${resultOrder.customerName}.',
      order: resultOrder,
    );
  }

  /// Creates an order (defaulting to PENDING_PAYMENT awaiting confirmation)
  /// via backend REST API or offline fallback, and persists session state.
  Future<OrderTicketEntity?> checkoutOrder({
    String? customerName,
    String? customerIdentityNumber,
    String? customerPhoneOrEmail,
    PaymentMethod paymentMethod = PaymentMethod.qris,
    bool saveProfile = true,
    bool autoConfirmPayment = false,
  }) async {
    if (_selectedSeats.isEmpty || _isCheckingOut) return null;

    if (saveProfile &&
        (customerName?.trim().isNotEmpty ?? false) &&
        (customerIdentityNumber?.trim().isNotEmpty ?? false) &&
        (customerPhoneOrEmail?.trim().isNotEmpty ?? false)) {
      _savedBuyerProfile = SavedBuyerProfile(
        name: customerName!.trim(),
        identityNumber: customerIdentityNumber!.trim(),
        phoneOrEmail: customerPhoneOrEmail!.trim(),
      );
    }

    final chosenAddOns = selectedAddOnSelections;
    final addOnsTotal = addOnsTotalIdr;

    if (!_backendReachable) {
      final subtotal = subtotalPriceIdr;
      final fee = serviceFeeIdr;
      final discount = discountIdr;
      final promoCode = activePromoCode;
      final total = totalPriceIdr;
      final booked = List<SeatEntity>.from(_selectedSeats);
      final firstStand = _stands.firstWhere(
        (s) => s.id == booked.first.standId,
        orElse: () => _selectedStand,
      );
      final pickupBooth = chosenAddOns.isEmpty
          ? null
          : 'Booth Gate ${firstStand.gateLabel} • ${firstStand.sectorCode}';
      final bookingCode =
          '${_match.venueShortCode}-${1000 + (booked.first.displayCode.hashCode.abs() % 8999)}';
      final payPrefix = paymentMethod.apiValue.toUpperCase().substring(0, 2);
      final payNum = 100000 + (DateTime.now().millisecondsSinceEpoch % 899999);
      final deadlineMs = autoConfirmPayment
          ? null
          : DateTime.now().millisecondsSinceEpoch +
                pendingPaymentWindowSeconds * 1000;
      final order = OrderTicketEntity(
        bookingCode: bookingCode,
        match: _match,
        seats: booked,
        subtotalIdr: subtotal,
        serviceFeeIdr: fee,
        addOns: chosenAddOns,
        addOnsTotalIdr: addOnsTotal,
        pickupBoothLabel: pickupBooth,
        discountIdr: discount,
        promoCode: promoCode,
        totalPriceIdr: total,
        customerName: customerName?.trim().isNotEmpty == true
            ? customerName!.trim()
            : 'Penonton GBK',
        customerIdentityNumber:
            customerIdentityNumber?.trim().isNotEmpty == true
            ? customerIdentityNumber!.trim()
            : '-',
        customerPhoneOrEmail: customerPhoneOrEmail?.trim().isNotEmpty == true
            ? customerPhoneOrEmail!.trim()
            : '-',
        paymentMethod: paymentMethod,
        paymentReference: 'PAY-$payPrefix-$payNum',
        paymentStatus: autoConfirmPayment
            ? OrderPaymentStatus.paid
            : OrderPaymentStatus.pendingPayment,
        paymentDeadlineAtMs: deadlineMs,
        qrPayload: 'TICKET:$bookingCode:${_match.id}',
        createdAtIso: DateTime.now().toIso8601String(),
      );
      _applyOrderSeatStatus(
        order,
        autoConfirmPayment ? SeatStatus.sold : SeatStatus.reserved,
      );
      _selectedSeats.clear();
      _selectedAddOns.clear();
      _stopLockTimer();
      _focusedSeatForPov = _findFirstAvailableSeat(_selectedStand.id);
      _appliedPromo = null;
      _recordOrder(order);
      unawaited(_persistLocalSession());
      notifyListeners();
      return order;
    }

    _isCheckingOut = true;
    notifyListeners();

    final seatsToBook = List<SeatEntity>.from(_selectedSeats);
    final affectedStands = seatsToBook.map((s) => s.standId).toSet();
    final promoToSend = activePromoCode;
    final addOnsPayload = chosenAddOns
        .map((item) => {'id': item.id, 'quantity': item.quantity})
        .toList();

    try {
      final order = await _apiClient.checkout(
        matchId: _match.id,
        seatIds: seatsToBook.map((s) => s.id).toList(),
        userId: userId,
        customerName: customerName,
        customerIdentityNumber: customerIdentityNumber,
        customerPhoneOrEmail: customerPhoneOrEmail,
        paymentMethod: paymentMethod,
        promoCode: promoToSend,
        autoConfirm: autoConfirmPayment,
        addOns: addOnsPayload.isEmpty ? null : addOnsPayload,
      );
      if (_disposed) return null;
      _appliedPromo = null;
      _selectedAddOns.clear();
      _recordOrder(order);
      _applyOrderSeatStatus(
        order,
        order.isPaid ? SeatStatus.sold : SeatStatus.reserved,
      );
      _selectedSeats.clear();
      _stopLockTimer();
      _focusedSeatForPov = _findFirstAvailableSeat(_selectedStand.id);
      unawaited(_persistLocalSession());
      return order;
    } on ApiException catch (e) {
      if (_disposed) return null;
      onRemoteNotice?.call(e.message);
      for (final stId in affectedStands) {
        await refreshStandSeats(stId);
      }
      return null;
    } catch (_) {
      if (_disposed) return null;
      onRemoteNotice?.call(
        'Gagal terhubung ke server backend saat checkout. Coba lagi.',
      );
      return null;
    } finally {
      _isCheckingOut = false;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  /// Simulates payment confirmation turning a PENDING_PAYMENT order into PAID.
  Future<OrderTicketEntity?> confirmOrderPayment(String bookingCode) async {
    if (_disposed) return null;
    if (_backendReachable) {
      try {
        final confirmed = await _apiClient.confirmOrderPayment(
          bookingCode: bookingCode,
          userId: userId,
        );
        if (_disposed) return null;
        _applyOrderSeatStatus(confirmed, SeatStatus.sold);
        _recordOrder(confirmed);
        unawaited(_persistLocalSession());
        notifyListeners();
        return confirmed;
      } on ApiException catch (e) {
        onRemoteNotice?.call(e.message);
        return null;
      } catch (_) {
        onRemoteNotice?.call('Gagal mengonfirmasi pembayaran ke server.');
        return null;
      }
    }

    final idx = _myOrders.indexWhere((o) => o.bookingCode == bookingCode);
    if (idx == -1) return null;
    final current = _myOrders[idx];
    if (current.isPaid) return current;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (current.paymentStatus == OrderPaymentStatus.expired ||
        (current.paymentDeadlineAtMs != null &&
            current.paymentDeadlineAtMs! <= nowMs)) {
      final expired = current.copyWithPayment(
        paymentStatus: OrderPaymentStatus.expired,
      );
      _applyOrderSeatStatus(expired, SeatStatus.available);
      _recordOrder(expired);
      unawaited(_persistLocalSession());
      notifyListeners();
      onRemoteNotice?.call('Batas waktu pembayaran telah habis.');
      return null;
    }

    final paid = current.copyWithPayment(
      paymentStatus: OrderPaymentStatus.paid,
      paymentDeadlineAtMs: null,
    );
    _applyOrderSeatStatus(paid, SeatStatus.sold);
    _recordOrder(paid);
    unawaited(_persistLocalSession());
    notifyListeners();
    return paid;
  }

  /// Cancels a PENDING_PAYMENT order and immediately releases held seats.
  Future<OrderTicketEntity?> cancelPendingOrder(String bookingCode) async {
    if (_disposed) return null;
    if (_backendReachable) {
      try {
        final cancelled = await _apiClient.cancelPendingOrder(
          bookingCode: bookingCode,
          userId: userId,
        );
        if (_disposed) return null;
        _applyOrderSeatStatus(cancelled, SeatStatus.available);
        _recordOrder(cancelled);
        unawaited(_persistLocalSession());
        notifyListeners();
        return cancelled;
      } on ApiException catch (e) {
        onRemoteNotice?.call(e.message);
        return null;
      } catch (_) {
        onRemoteNotice?.call('Gagal membatalkan pesanan ke server.');
        return null;
      }
    }

    final idx = _myOrders.indexWhere((o) => o.bookingCode == bookingCode);
    if (idx == -1) return null;
    final current = _myOrders[idx];
    if (current.isPaid) return null;

    final expired = current.copyWithPayment(
      paymentStatus: OrderPaymentStatus.expired,
      paymentDeadlineAtMs: null,
    );
    _applyOrderSeatStatus(expired, SeatStatus.available);
    _recordOrder(expired);
    unawaited(_persistLocalSession());
    notifyListeners();
    return expired;
  }

  /// Refunds a PAID non-checked-in order and immediately releases seats.
  Future<OrderTicketEntity?> refundPaidOrder(String bookingCode) async {
    if (_disposed) return null;
    if (_backendReachable) {
      try {
        final refunded = await _apiClient.refundPaidOrder(
          bookingCode: bookingCode,
          userId: userId,
        );
        if (_disposed) return null;
        _applyOrderSeatStatus(refunded, SeatStatus.available);
        _recordOrder(refunded);
        _focusedSeatForPov = _resolveFocusedSeat(_selectedStand.id);
        unawaited(_persistLocalSession());
        notifyListeners();
        return refunded;
      } on ApiException catch (e) {
        onRemoteNotice?.call(e.message);
        return null;
      } catch (_) {
        onRemoteNotice?.call('Gagal memproses refund tiket ke server.');
        return null;
      }
    }

    final idx = _myOrders.indexWhere((o) => o.bookingCode == bookingCode);
    if (idx == -1) return null;
    final current = _myOrders[idx];
    if (current.isCheckedIn) {
      onRemoteNotice?.call(
        'Tiket sudah dipakai check-in di gate dan tidak dapat di-refund.',
      );
      return null;
    }
    if (!current.isPaid) {
      onRemoteNotice?.call(
        'Hanya tiket berstatus PAID yang dapat diajukan refund.',
      );
      return null;
    }

    final refunded = current.copyWith(
      paymentStatus: OrderPaymentStatus.refunded,
      refundedAt: DateTime.now().toIso8601String(),
      clearPaymentDeadline: true,
    );
    _applyOrderSeatStatus(refunded, SeatStatus.available);
    _recordOrder(refunded);
    _focusedSeatForPov = _resolveFocusedSeat(_selectedStand.id);
    unawaited(_persistLocalSession());
    notifyListeners();
    return refunded;
  }

  /// Transfers ticket holder identity for a PAID non-checked-in order and
  /// rotates its QR payload so the previous holder's QR becomes invalid.
  Future<OrderTicketEntity?> transferOrderHolder({
    required String bookingCode,
    required String newCustomerName,
    required String newIdentityNumber,
    required String newPhoneOrEmail,
  }) async {
    if (_disposed) return null;
    final cleanName = newCustomerName.trim();
    final cleanId = newIdentityNumber.trim();
    final cleanContact = newPhoneOrEmail.trim();
    if (cleanName.isEmpty || cleanId.isEmpty || cleanContact.isEmpty) {
      onRemoteNotice?.call(
        'Lengkapi nama, NIK/ID, dan kontak penerima transfer tiket.',
      );
      return null;
    }

    if (_backendReachable) {
      try {
        final transferred = await _apiClient.transferOrderHolder(
          bookingCode: bookingCode,
          userId: userId,
          newCustomerName: cleanName,
          newIdentityNumber: cleanId,
          newPhoneOrEmail: cleanContact,
        );
        if (_disposed) return null;
        _recordOrder(transferred);
        unawaited(_persistLocalSession());
        notifyListeners();
        return transferred;
      } on ApiException catch (e) {
        onRemoteNotice?.call(e.message);
        return null;
      } catch (_) {
        onRemoteNotice?.call('Gagal mentransfer kepemilikan tiket ke server.');
        return null;
      }
    }

    final idx = _myOrders.indexWhere((o) => o.bookingCode == bookingCode);
    if (idx == -1) return null;
    final current = _myOrders[idx];
    if (current.isCheckedIn) {
      onRemoteNotice?.call(
        'Tiket sudah check-in di gate dan tidak dapat ditransfer.',
      );
      return null;
    }
    if (!current.isPaid) {
      onRemoteNotice?.call('Hanya tiket berstatus PAID yang dapat ditransfer.');
      return null;
    }

    final tsTag = DateTime.now().millisecondsSinceEpoch
        .toRadixString(36)
        .toUpperCase();
    final rotatedQr =
        'TICKET:${current.bookingCode}:${current.match.id}:T$tsTag';
    final transferred = current.copyWith(
      customerName: cleanName,
      customerIdentityNumber: cleanId,
      customerPhoneOrEmail: cleanContact,
      transferredAt: DateTime.now().toIso8601String(),
      qrPayload: rotatedQr,
    );
    _recordOrder(transferred);
    unawaited(_persistLocalSession());
    notifyListeners();
    return transferred;
  }

  void clearSelection() {
    final removedIds = _selectedSeats.map((s) => s.id).toList();
    for (final seat in _selectedSeats) {
      final list = _seatsByStand[seat.standId];
      if (list == null) continue;
      final idx = list.indexWhere((s) => s.id == seat.id);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(status: SeatStatus.available);
      }
    }
    _selectedSeats.clear();
    _stopLockTimer();
    notifyListeners();
    if (_backendReachable && removedIds.isNotEmpty) {
      unawaited(_syncUnlockSeats(removedIds));
    }
  }

  SeatEntity? _findBestFocusSeat(String standId) {
    for (final s in _selectedSeats) {
      if (s.standId == standId) return s;
    }
    return _findFirstAvailableSeat(standId);
  }

  SeatEntity? _findFirstAvailableSeat(String standId) {
    final list = _seatsByStand[standId] ?? const [];
    final stand = _stands.firstWhere(
      (s) => s.id == standId,
      orElse: () => _selectedStand,
    );
    final midCol = (stand.seatsPerRow ~/ 2) - 1;
    final centerCandidates =
        list.where((s) => s.status == SeatStatus.available).toList()
          ..sort((a, b) {
            final da = (a.rowIndex - 2).abs() * 3 + (a.colIndex - midCol).abs();
            final db = (b.rowIndex - 2).abs() * 3 + (b.colIndex - midCol).abs();
            return da.compareTo(db);
          });
    if (centerCandidates.isNotEmpty) return centerCandidates.first;
    return list.isNotEmpty ? list.first : null;
  }

  void _syncTimerFromExpiresAt(int expiresAtMs) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final secs = ((expiresAtMs - nowMs) / 1000).ceil().clamp(
      1,
      _serverLockTtlSeconds,
    );
    _startOrResetLockTimer(seconds: secs);
  }

  void _startOrResetLockTimer({int seconds = lockDurationSeconds}) {
    _remainingLockSeconds = seconds;
    _lockTimer?.cancel();
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      if (_remainingLockSeconds <= 1) {
        clearSelection();
      } else {
        _remainingLockSeconds--;
        notifyListeners();
      }
    });
  }

  void _stopLockTimer() {
    _lockTimer?.cancel();
    _lockTimer = null;
    _remainingLockSeconds = 0;
  }

  String? _findSeatDisplayCode(String standId, String seatId) {
    final list = _seatsByStand[standId];
    if (list == null) return null;
    for (final seat in list) {
      if (seat.id == seatId) return seat.displayCode;
    }
    return null;
  }

  Future<void> toggleCrowdSimulator() async {
    if (_isCrowdSimRunning) {
      await stopCrowdSimulator();
    } else {
      await startCrowdSimulator();
    }
  }

  Future<void> startCrowdSimulator() async {
    if (_disposed) return;
    if (_backendReachable) {
      try {
        final status = await _apiClient.startCrowdSimulator(
          matchId: _match.id,
          intervalMs: 1800,
        );
        if (_disposed) return;
        _isCrowdSimRunning = status.running;
        _lastSimulatorActivity =
            'Demo Crowd WebSocket aktif di ${_match.venueShortCode}';
        notifyListeners();
        return;
      } catch (_) {
        // Fallback smoothly to offline simulation below.
      }
    }

    _simTimer?.cancel();
    _isCrowdSimRunning = true;
    _runLocalCrowdStep();
    _simTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      if (_disposed || !_isCrowdSimRunning) return;
      _runLocalCrowdStep();
    });
    notifyListeners();
  }

  Future<void> stopCrowdSimulator() async {
    _simTimer?.cancel();
    _simTimer = null;
    for (final t in _simBurstTimers) {
      t.cancel();
    }
    _simBurstTimers.clear();
    _isCrowdSimRunning = false;

    if (_backendReachable) {
      try {
        await _apiClient.stopCrowdSimulator();
      } catch (_) {}
    }

    _releaseAllLocalSimLocks();
    if (!_disposed) {
      _lastSimulatorActivity = 'Simulasi crowd dihentikan';
      notifyListeners();
    }
  }

  Future<int> triggerCrowdBurst({int count = 4}) async {
    if (_disposed) return 0;
    if (_backendReachable) {
      try {
        final res = await _apiClient.triggerCrowdBurst(
          matchId: _match.id,
          count: count,
        );
        if (_disposed) return 0;
        if (res.lockedCount > 0) {
          _lastSimulatorActivity =
              'Gelombang +${res.lockedCount} kursi dikunci di ${_match.venueShortCode}';
          notifyListeners();
        }
        return res.lockedCount;
      } catch (_) {
        // Fallback to local burst simulation.
      }
    }

    int locked = 0;
    final created = <({String standId, String seatId, String userId})>[];
    for (int i = 0; i < count; i++) {
      final pick = _lockOneLocalSimSeat();
      if (pick != null) {
        created.add(pick);
        locked++;
      }
    }
    if (created.isNotEmpty) {
      _lastSimulatorActivity =
          'Gelombang +$locked kursi dikunci di ${_match.venueShortCode}';
      notifyListeners();
      final timer = Timer(const Duration(seconds: 8), () {
        if (_disposed) return;
        for (final entry in created) {
          _releaseLocalSimSeat(entry);
        }
      });
      _simBurstTimers.add(timer);
    }
    return locked;
  }

  void _runLocalCrowdStep() {
    if (_disposed) return;
    final rng = math.Random();
    if (_localSimLocks.length >= 4 && rng.nextDouble() < 0.45) {
      final oldest = _localSimLocks.removeAt(0);
      _releaseLocalSimSeat(oldest);
      _simulatedEventsCount++;
      final seatCode = _findSeatDisplayCode(oldest.standId, oldest.seatId);
      _lastSimulatorActivity =
          'Kunci dilepas: ${standById(oldest.standId).shortCode} ${seatCode ?? oldest.seatId}';
      notifyListeners();
      return;
    }
    _lockOneLocalSimSeat();
  }

  ({String standId, String seatId, String userId})? _lockOneLocalSimSeat() {
    final candidates = <SeatEntity>[];
    for (final st in _stands) {
      final list = _seatsByStand[st.id] ?? const [];
      for (final s in list) {
        if (s.status == SeatStatus.available) {
          candidates.add(s);
        }
      }
    }
    if (candidates.isEmpty) return null;

    final pick = candidates[math.Random().nextInt(candidates.length)];
    final botId = 'sim-crowd-local-${++_simSeq}';
    handleWsEvent({
      'type': 'SEAT_LOCKED',
      'payload': {
        'matchId': _match.id,
        'standId': pick.standId,
        'seatIds': [pick.id],
        'userId': botId,
        'expiresAt': DateTime.now().millisecondsSinceEpoch + 12000,
      },
    });
    final rec = (standId: pick.standId, seatId: pick.id, userId: botId);
    _localSimLocks.add(rec);
    return rec;
  }

  void _releaseLocalSimSeat(
    ({String standId, String seatId, String userId}) rec,
  ) {
    _localSimLocks.remove(rec);
    handleWsEvent({
      'type': 'SEAT_UNLOCKED',
      'payload': {
        'matchId': _match.id,
        'standId': rec.standId,
        'seatIds': [rec.seatId],
        'reason': 'released',
      },
    });
  }

  void _releaseAllLocalSimLocks() {
    final snapshot = List.of(_localSimLocks);
    _localSimLocks.clear();
    for (final entry in snapshot) {
      _releaseLocalSimSeat(entry);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _simTimer?.cancel();
    for (final t in _simBurstTimers) {
      t.cancel();
    }
    _simBurstTimers.clear();
    _lockTimer?.cancel();
    _wsReconnectTimer?.cancel();
    _wsHandle?.close();
    super.dispose();
  }
}
