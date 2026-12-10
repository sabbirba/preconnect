import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/mercure_service.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/api/seat_stream.dart';
import 'package:preconnect/model/advising_phase.dart';
import 'package:preconnect/tools/advising_background.dart';

enum TargetSectionStatus {
  idle,
  watching,
  adding,
  added,
  failed,
  skippedZeroSeats,
}

bool isMissingAdvisingPhaseResponse(ApiException error) {
  return const <int>{400, 404, 412}.contains(error.statusCode);
}

String advisingErrorMessage(Object error) {
  if (error is TimeoutException) return 'Connect request timed out';
  if (error is StateError) return error.message;
  final message = '$error';
  if (message.contains('Failed to fetch') ||
      message.contains('ClientException') ||
      message.contains('SocketException') ||
      message.contains('Failed host lookup') ||
      message.contains('Connection refused') ||
      message.contains('Connection timed out')) {
    return 'Could not reach the Connect API';
  }
  return _connectErrorMessage(message) ??
      message.replaceAll(RegExp(r'https?://\S+'), 'Connect API');
}

String? _connectErrorMessage(String raw) {
  final start = raw.indexOf('{');
  final end = raw.lastIndexOf('}');
  if (start == -1 || end <= start) return null;
  try {
    final decoded = jsonDecode(raw.substring(start, end + 1));
    final message = decoded is Map ? decoded['message'] : null;
    if (message is! String || message.trim().isEmpty) return null;
    return message.replaceAll('\n', ' ').trim();
  } on FormatException {
    return null;
  }
}

bool applySeatCounts(
  Map<int, SeatStatusDetailsResponse> details,
  List<SeatCount> counts,
  Set<int> watched,
) {
  var touched = false;
  for (final count in counts) {
    final current = details[count.sectionId];
    if (current == null) continue;
    details[count.sectionId] = current.withSeats(
      consumed: count.consumed,
      total: count.capacity,
    );
    if (watched.contains(count.sectionId)) touched = true;
  }
  return touched;
}

mixin ActivityLogger on ChangeNotifier {
  static const int _maxLogs = 200;
  static Duration linkGrace = const Duration(seconds: 15);
  final List<String> activityLogs = <String>[];
  List<ValueListenable<bool>> _links = const [];
  Timer? _linkTimer;
  bool _linkLost = false;

  String get helperName;

  void alert(String title, String body) =>
      AdvisingBackground.alert(title, body);

  void watchLinks(List<ValueListenable<bool>> links) {
    unwatchLinks();
    _links = links;
    for (final link in links) {
      link.addListener(_onLinkChanged);
    }
    _onLinkChanged();
  }

  void unwatchLinks() {
    for (final link in _links) {
      link.removeListener(_onLinkChanged);
    }
    _links = const [];
    _linkTimer?.cancel();
    _linkTimer = null;
    _linkLost = false;
  }

  bool get _linksUp => _links.every((link) => link.value);

  void _onLinkChanged() {
    if (_links.isEmpty) return;
    if (_linksUp) {
      _linkTimer?.cancel();
      _linkTimer = null;
      if (!_linkLost) return;
      _linkLost = false;
      addLog('Live connection restored');
      alert('$helperName Reconnected', 'Live updates are back.');
      return;
    }
    if (_linkLost || _linkTimer != null) return;
    _linkTimer = Timer(linkGrace, () {
      _linkTimer = null;
      if (_links.isEmpty || _linksUp) return;
      _linkLost = true;
      addLog('Live connection lost, reconnecting');
      alert(
        '$helperName Lost Connection',
        'Reconnecting automatically. Keep PreConnect open.',
      );
    });
  }

  void addLog(String text) {
    final timeStr = DateTime.now().toIso8601String().substring(11, 19);
    activityLogs.insert(0, '[$timeStr] $text');
    if (activityLogs.length > _maxLogs) activityLogs.removeLast();
    notifyListeners();
  }
}

class AdvisingSectionRecord {
  final int sectionId;
  final int? advisingSectionId;
  final int? courseId;
  final String courseCode;
  final String? courseName;
  final String sectionName;
  final int capacity;
  final int consumedSeat;
  final int courseCredit;
  final String? faculty;
  final String? roomNumber;
  final int? labSectionId;
  final String? labSectionName;

  const AdvisingSectionRecord({
    required this.sectionId,
    this.advisingSectionId,
    this.courseId,
    required this.courseCode,
    this.courseName,
    required this.sectionName,
    required this.capacity,
    required this.consumedSeat,
    required this.courseCredit,
    this.faculty,
    this.roomNumber,
    this.labSectionId,
    this.labSectionName,
  });

  int get remainingSeats => capacity - consumedSeat;

  factory AdvisingSectionRecord.fromJson(Map<String, dynamic> json) {
    return AdvisingSectionRecord(
      sectionId: _nullableInt(json, 'sectionId') ?? _requiredInt(json, 'id'),
      advisingSectionId: _nullableInt(json, 'advisingSectionId'),
      courseId: _nullableInt(json, 'courseId'),
      courseCode:
          _nullableString(json, 'courseCode') ?? _requiredString(json, 'code'),
      courseName:
          _nullableString(json, 'name') ?? _nullableString(json, 'courseName'),
      sectionName:
          _nullableString(json, 'sectionName') ??
          _requiredString(json, 'section'),
      capacity: _nullableInt(json, 'capacity') ?? 0,
      consumedSeat: _nullableInt(json, 'consumedSeat') ?? 0,
      courseCredit: _nullableInt(json, 'courseCredit') ?? 0,
      faculty: () {
        final v = json['faculties'] ?? json['faculty'];
        if (v is Map) {
          final m = v.cast<String, dynamic>();
          final s = '${m['shortName'] ?? ''}'.trim();
          if (s.isNotEmpty) return s;
          final n = '${m['staffName'] ?? m['name'] ?? ''}'.trim();
          return n.isEmpty ? null : n;
        }
        final s = v?.toString().trim();
        return (s == null || s.isEmpty) ? null : s;
      }(),
      roomNumber:
          _nullableString(json, 'roomNumber') ??
          _nullableString(json, 'roomName'),
      labSectionId: _nullableInt(json, 'labSectionId'),
      labSectionName: _nullableString(json, 'labSectionName'),
    );
  }
}

class TargetSectionItem {
  final int sectionId;
  final int courseId;
  final String courseCode;
  final String? courseName;
  final String sectionName;
  final int capacity;
  final int consumedSeat;
  final int courseCredit;
  final int? labSectionId;
  final String? labSectionName;
  final AdvisingReplacementSource? replacement;
  TargetSectionStatus status;
  DateTime? lastAttempt;
  String? message;

  TargetSectionItem({
    required this.sectionId,
    required this.courseId,
    required this.courseCode,
    this.courseName,
    required this.sectionName,
    required this.capacity,
    required this.consumedSeat,
    required this.courseCredit,
    this.labSectionId,
    this.labSectionName,
    this.replacement,
    this.status = TargetSectionStatus.idle,
    this.lastAttempt,
    this.message,
  });

  int get remainingSeats => capacity - consumedSeat;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'sectionId': sectionId,
    'courseId': courseId,
    'courseCode': courseCode,
    if (courseName != null) 'courseName': courseName,
    'sectionName': sectionName,
    'capacity': capacity,
    'consumedSeat': consumedSeat,
    'courseCredit': courseCredit,
    if (labSectionId != null) 'labSectionId': labSectionId,
    if (labSectionName != null) 'labSectionName': labSectionName,
    if (replacement != null) 'replacement': replacement!.toJson(),
  };

  factory TargetSectionItem.fromJson(Map<String, dynamic> json) {
    final rep = json['replacement'];
    final repMap = rep is Map ? rep.cast<String, dynamic>() : null;
    return TargetSectionItem(
      sectionId: _requiredInt(json, 'sectionId'),
      courseId: _requiredInt(json, 'courseId'),
      courseCode: _requiredString(json, 'courseCode'),
      courseName: _nullableString(json, 'courseName'),
      sectionName: _requiredString(json, 'sectionName'),
      capacity: _nullableInt(json, 'capacity') ?? 0,
      consumedSeat: _nullableInt(json, 'consumedSeat') ?? 0,
      courseCredit: _nullableInt(json, 'courseCredit') ?? 0,
      labSectionId: _nullableInt(json, 'labSectionId'),
      labSectionName: _nullableString(json, 'labSectionName'),
      replacement: repMap != null
          ? AdvisingReplacementSource.fromJson(repMap)
          : null,
    );
  }
}

class AdvisingReplacementSource {
  const AdvisingReplacementSource({
    required this.sectionId,
    required this.courseCode,
    required this.sectionName,
  });

  final int sectionId;
  final String courseCode;
  final String sectionName;

  String get groupKey => 'replace:$sectionId';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'sectionId': sectionId,
    'courseCode': courseCode,
    'sectionName': sectionName,
  };

  factory AdvisingReplacementSource.fromJson(Map<String, dynamic> json) {
    return AdvisingReplacementSource(
      sectionId: _requiredInt(json, 'sectionId'),
      courseCode: _requiredString(json, 'courseCode'),
      sectionName: _requiredString(json, 'sectionName'),
    );
  }
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  final parsed = value is num ? value.toInt() : int.tryParse('$value');
  if (parsed == null) throw FormatException('Missing or invalid $key.');
  return parsed;
}

int? _nullableInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  final parsed = value is num ? value.toInt() : int.tryParse('$value');
  if (parsed == null) throw FormatException('Invalid $key.');
  return parsed;
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key]?.toString().trim() ?? '';
  if (value.isEmpty) throw FormatException('Missing or invalid $key.');
  return value;
}

String? _nullableString(Map<String, dynamic> json, String key) {
  final value = json[key]?.toString().trim();
  return value == null || value.isEmpty ? null : value;
}

List<AdvisingSectionRecord> parseAdvisedSectionsResponse(String body) {
  final decoded = jsonDecode(body);
  final list = switch (decoded) {
    final List<dynamic> value => value,
    final Map<dynamic, dynamic> value when value['sections'] is List =>
      value['sections'] as List<dynamic>,
    final Map<dynamic, dynamic> value when value['courses'] is List =>
      value['courses'] as List<dynamic>,
    final Map<dynamic, dynamic> value when value['data'] is List =>
      value['data'] as List<dynamic>,
    _ => throw const FormatException('Invalid advised sections response.'),
  };
  final sections = <int, AdvisingSectionRecord>{};
  for (final item in list) {
    if (item is! Map) continue;
    final section = AdvisingSectionRecord.fromJson(
      item.cast<String, dynamic>(),
    );
    sections[section.sectionId] = section;
  }
  return sections.values.toList(growable: false);
}

String? parseActiveAdvisingSessionId(String body, AdvisingPhase phase) {
  final decoded = jsonDecode(body);
  if (decoded is! List) {
    throw const FormatException('Invalid active advising sessions response.');
  }
  for (final item in decoded) {
    if (item is! Map) {
      throw const FormatException('Invalid active advising session record.');
    }
    final json = item.cast<String, dynamic>();
    final responsePhase = _requiredString(json, 'advisingPhase').toUpperCase();
    if (responsePhase != phase.queryValue) continue;
    final id = _requiredString(json, 'id');
    return id;
  }
  return null;
}

class AdvisingHelperService {
  static final AdvisingHelperService _instance =
      AdvisingHelperService._internal();
  factory AdvisingHelperService() => _instance;
  AdvisingHelperService._internal();

  final ApiClient _client = ApiClient();

  Map<String, String> buildRequestHeaders({
    String? publicKey,
    String contentType = 'application/json',
  }) {
    return <String, String>{
      'Content-Type': contentType,
      'Accept': 'application/json, text/plain, */*',
      'x-realm': 'bracu',
      'x-source': '3',
      if (publicKey != null && publicKey.isNotEmpty)
        'x-advising-session': publicKey,
    };
  }

  Future<String?> fetchActiveSessionId(
    String studentId, {
    required AdvisingPhase phase,
  }) async {
    if (phase == AdvisingPhase.selfRegistration) {
      final sessionKey = DateTime.now().millisecondsSinceEpoch.toString();
      final url =
          '${ApiConfig.connectApiBase}${ApiConfig.selfRegistrationSessionPath(studentId, sessionKey)}';
      try {
        final res = await _client.authenticatedRequest(
          'POST',
          url,
          body: '',
          additionalHeaders: buildRequestHeaders(contentType: 'text/plain'),
          acceptedStatusCodes: const <int>{200, 201},
        );
        if (res.statusCode == 200 || res.statusCode == 201) {
          return sessionKey;
        }
      } catch (_) {}
      return null;
    }

    final url =
        '${ApiConfig.connectApiBase}${ApiConfig.advisingPath(studentId)}'
        '?advisingPhase=${phase.queryValue}';
    final response = await _client.authenticatedGet(
      url,
      additionalHeaders: buildRequestHeaders(),
      bypassCache: true,
    );
    return parseActiveAdvisingSessionId(response.body, phase);
  }

  Future<List<AdvisingSectionRecord>> fetchAdvisedSections(
    String portfolioId, {
    required AdvisingPhase phase,
    required String publicKey,
  }) async {
    final url =
        '${ApiConfig.connectApiBase}${ApiConfig.studentCoursesForPhasePath(portfolioId, phase)}';
    final headers = buildRequestHeaders(publicKey: publicKey);

    final res = await _client.authenticatedGet(
      url,
      additionalHeaders: headers,
      bypassCache: true,
    );

    if (res.statusCode == 200) {
      return parseAdvisedSectionsResponse(res.body);
    }
    throw ApiException(res.statusCode, res.body);
  }

  Future<Map<int, SeatStatusDetailsResponse>> fetchRealtimeSections({
    String? portfolioId,
    AdvisingPhase? phase,
    String? publicKey,
  }) async {
    if (portfolioId != null && phase != null) {
      try {
        final url =
            '${ApiConfig.connectApiBase}${ApiConfig.advisingSectionsPath(portfolioId, phase: phase)}';
        final headers = buildRequestHeaders(publicKey: publicKey);
        final res = await _client.authenticatedGet(
          url,
          additionalHeaders: headers,
          bypassCache: true,
        );
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          final list = switch (decoded) {
            final List<dynamic> value => value,
            final Map<dynamic, dynamic> value when value['sections'] is List =>
              value['sections'] as List<dynamic>,
            final Map<dynamic, dynamic> value when value['data'] is List =>
              value['data'] as List<dynamic>,
            _ => null,
          };
          if (list != null) {
            final result = parseSeatSectionList(list);
            if (result.isNotEmpty) return result;
          }
        }
      } catch (_) {}
    }
    return SeatStatusService().preloadData(forceRefresh: false);
  }

  Future<void> addSection({
    required String portfolioId,
    required int sectionId,
    required String publicKey,
    required AdvisingPhase phase,
  }) => _mutateSection(
    'POST',
    const <int>{200, 201},
    portfolioId,
    sectionId,
    publicKey,
    phase,
  );

  Future<void> dropSection({
    required String portfolioId,
    required int sectionId,
    required String publicKey,
    required AdvisingPhase phase,
  }) => _mutateSection(
    'DELETE',
    const <int>{200, 204},
    portfolioId,
    sectionId,
    publicKey,
    phase,
  );

  Future<void> _mutateSection(
    String method,
    Set<int> acceptedStatusCodes,
    String portfolioId,
    int sectionId,
    String publicKey,
    AdvisingPhase phase,
  ) async {
    final headers = buildRequestHeaders(publicKey: publicKey);
    await _client.authenticatedRequest(
      method,
      '${ApiConfig.connectApiBase}${ApiConfig.advisingStudentCoursesPath(phase)}',
      body: jsonEncode({
        'studentPortfolioId': int.parse(portfolioId),
        'sectionId': sectionId,
      }),
      additionalHeaders: headers,
      acceptedStatusCodes: acceptedStatusCodes,
    );
  }

  Future<void> confirmAdvising({
    required String portfolioId,
    required String publicKey,
    required AdvisingPhase phase,
  }) async {
    final headers = buildRequestHeaders(
      publicKey: publicKey,
      contentType: 'text/plain',
    );

    final url =
        '${ApiConfig.connectApiBase}${ApiConfig.advisingConfirmPath(portfolioId)}';

    await _client.authenticatedRequest(
      'POST',
      url,
      body: '',
      additionalHeaders: headers,
      acceptedStatusCodes: const <int>{200, 201, 204},
    );
  }
}

class AdvisingAutoEngine extends ChangeNotifier with ActivityLogger {
  static final AdvisingAutoEngine _instance = AdvisingAutoEngine._internal();
  factory AdvisingAutoEngine() => _instance;
  AdvisingAutoEngine._internal();

  static AdvisingAutoEngine get instance => _instance;

  static const Duration _detailsRetryMin = Duration(seconds: 2);
  static const Duration _detailsRetryMax = Duration(seconds: 30);

  @override
  String get helperName => 'Advising Helper';

  Timer? _detailsRetry;
  Duration _detailsRetryDelay = _detailsRetryMin;

  final AdvisingHelperService _service = AdvisingHelperService();
  final List<TargetSectionItem> targetSections = <TargetSectionItem>[];
  List<AdvisingSectionRecord> enrolledSections = <AdvisingSectionRecord>[];

  bool isRunning = false;
  bool _isTicking = false;
  bool _tickAgain = false;
  bool _isLoadingDetails = false;
  String? _lastOfferedSectionsError;
  Map<int, SeatStatusDetailsResponse>? _lastKnownDetails;
  int _runGeneration = 0;
  StreamSubscription<List<SeatCount>>? _seats;
  StreamSubscription<MercureEvent>? _otherSession;
  String? portfolioId;
  String? publicKey;
  Future<void> Function()? onSectionAdded;
  VoidCallback? onReplacementCompleted;
  late AdvisingPhase phase;

  bool get hasCompletedQueue =>
      targetSections.isNotEmpty &&
      targetSections.every((item) => item.status == TargetSectionStatus.added);

  bool clearCompletedQueue() {
    if (!hasCompletedQueue) return false;
    if (isRunning) stop(reason: 'All planned sections are enrolled.');
    notifyListeners();
    return true;
  }

  void syncTargets(List<TargetSectionItem> desired) {
    final desiredIds = {for (final item in desired) item.sectionId};
    final removed = targetSections
        .where(
          (item) =>
              !desiredIds.contains(item.sectionId) &&
              item.status != TargetSectionStatus.adding,
        )
        .toList();
    for (final item in removed) {
      targetSections.remove(item);
      if (item.status != TargetSectionStatus.added) {
        addLog('Removed: ${item.courseCode} Section ${item.sectionName}');
      }
    }
    final existingIds = {for (final item in targetSections) item.sectionId};
    for (final item in desired) {
      if (existingIds.contains(item.sectionId)) continue;
      targetSections.add(item);
      final replacement = item.replacement;
      addLog(
        replacement == null
            ? 'Queued: ${item.courseCode} Section ${item.sectionName}'
            : 'Queued replacement: ${replacement.courseCode} Sec '
                  '${replacement.sectionName} → ${item.courseCode} Sec '
                  '${item.sectionName}',
      );
    }
    if (isRunning && targetSections.isEmpty) {
      stop();
      return;
    }
    if (isRunning && hasCompletedQueue) {
      stop(reason: 'All planned sections are enrolled.');
      return;
    }
    notifyListeners();
    if (isRunning) unawaited(_tick());
  }

  void reset({bool keepQueue = false}) {
    _runGeneration++;
    isRunning = false;
    _stopSeats();
    _cancelDetailsRetry();
    _lastOfferedSectionsError = null;
    _lastKnownDetails = null;
    portfolioId = null;
    publicKey = null;
    onSectionAdded = null;
    onReplacementCompleted = null;
    if (keepQueue) {
      for (final item in targetSections) {
        if (item.status == TargetSectionStatus.watching ||
            item.status == TargetSectionStatus.adding) {
          item.status = TargetSectionStatus.idle;
        }
      }
    } else {
      targetSections.clear();
    }
    activityLogs.clear();
    unawaited(AdvisingBackground.stop());
    unawaited(AdvisingBackground.setKeepAwake(false));
    notifyListeners();
  }

  void start({
    required String portfolioId,
    required String publicKey,
    required AdvisingPhase phase,
    Future<void> Function()? onSectionAdded,
    VoidCallback? onReplacementCompleted,
  }) {
    if (isRunning) return;
    _runGeneration++;
    this.portfolioId = portfolioId;
    this.publicKey = publicKey;
    this.phase = phase;
    this.onSectionAdded = onSectionAdded;
    this.onReplacementCompleted = onReplacementCompleted;
    _lastOfferedSectionsError = null;
    isRunning = true;
    addLog('Advising Helper started');
    unawaited(
      AdvisingBackground.start(
        title: 'Advising Helper Active',
        message: 'Monitoring ${targetSections.length} target section(s)',
      ),
    );
    unawaited(AdvisingBackground.setKeepAwake(true));
    unawaited(AdvisingBackground.requestBatteryOptimizationExemptionIfNeeded());

    _lastKnownDetails = null;
    _seats?.cancel();
    _seats = SeatStream.instance.updates.listen(_applySeats);
    _otherSession?.cancel();
    _otherSession = MercureService.instance.events
        .where((event) => event.type == 'CROSS_SYSTEM_ADVISING')
        .listen(_onAdvisingOpened);
    MercureService.instance.hold(this);
    watchLinks([
      SeatStream.instance.connected,
      MercureService.instance.connected,
    ]);
    unawaited(_loadDetails(_runGeneration));
  }

  void _stopSeats() {
    unawaited(_seats?.cancel());
    _seats = null;
    unawaited(_otherSession?.cancel());
    _otherSession = null;
    MercureService.instance.release(this);
    unwatchLinks();
  }

  void _cancelDetailsRetry() {
    _detailsRetry?.cancel();
    _detailsRetry = null;
    _detailsRetryDelay = _detailsRetryMin;
  }

  void _retryDetails(int runGeneration) {
    if (_detailsRetry != null) return;
    final delay = _detailsRetryDelay;
    final doubled = delay * 2;
    _detailsRetryDelay = doubled > _detailsRetryMax
        ? _detailsRetryMax
        : doubled;
    _detailsRetry = Timer(delay, () {
      _detailsRetry = null;
      if (!isRunning || runGeneration != _runGeneration) return;
      unawaited(_loadDetails(runGeneration));
    });
  }

  void _onAdvisingOpened(MercureEvent event) {
    final data = event.data;
    if (data is! Map || '${data['portfolioId']}' != portfolioId) return;
    if (data['publicKey'] == null || data['publicKey'] == publicKey) return;
    addLog('Advising was opened in another window or device');
    stop(reason: 'Advising was opened in another window or device.');
  }

  Future<void> _loadDetails(int runGeneration) async {
    if (_isLoadingDetails) return;
    _isLoadingDetails = true;
    try {
      final details = await _service.fetchRealtimeSections(
        portfolioId: portfolioId,
        phase: phase,
        publicKey: publicKey,
      );
      if (!isRunning || runGeneration != _runGeneration) return;
      if (details.isEmpty) throw StateError('Could not load sections');
      _lastKnownDetails = Map.of(details);
      _lastOfferedSectionsError = null;
      _cancelDetailsRetry();
    } catch (error) {
      if (!isRunning || runGeneration != _runGeneration) return;
      final message = advisingErrorMessage(error);
      if (_lastOfferedSectionsError != message) {
        _lastOfferedSectionsError = message;
        addLog('Realtime Connect refresh warning: $message');
        alert('Advising Helper Retrying', '$message. Retrying automatically.');
      }
      _retryDetails(runGeneration);
      for (final item in targetSections) {
        if (item.status == TargetSectionStatus.added ||
            item.status == TargetSectionStatus.adding) {
          continue;
        }
        item.status = TargetSectionStatus.watching;
        item.message = message;
      }
      notifyListeners();
      return;
    } finally {
      _isLoadingDetails = false;
    }
    await _tick();
  }

  void _applySeats(List<SeatCount> counts) {
    if (!isRunning) return;
    final details = _lastKnownDetails;
    if (details == null) {
      unawaited(_loadDetails(_runGeneration));
      return;
    }
    final watched = {
      for (final item in targetSections)
        if (item.status != TargetSectionStatus.added &&
            item.status != TargetSectionStatus.adding)
          item.sectionId,
    };
    if (applySeatCounts(details, counts, watched)) unawaited(_tick());
  }

  void stop({String? reason}) {
    if (!isRunning) return;
    _runGeneration++;
    isRunning = false;
    _stopSeats();
    _cancelDetailsRetry();
    for (final item in targetSections) {
      if (item.status == TargetSectionStatus.watching ||
          item.status == TargetSectionStatus.adding) {
        item.status = TargetSectionStatus.idle;
      }
    }
    unawaited(AdvisingBackground.stop());
    unawaited(AdvisingBackground.setKeepAwake(false));
    addLog('Advising Helper stopped');
    if (reason != null) alert('Advising Helper Stopped', reason);
  }

  Future<void> _tick() async {
    if (!isRunning || portfolioId == null || publicKey == null) return;
    if (_isTicking) {
      _tickAgain = true;
      return;
    }
    _isTicking = true;
    final runGeneration = _runGeneration;
    try {
      do {
        _tickAgain = false;
        await _evaluate(runGeneration);
      } while (_tickAgain && isRunning && runGeneration == _runGeneration);
    } finally {
      _isTicking = false;
    }
  }

  Future<void> _evaluate(int runGeneration) async {
    final detailsMap = _lastKnownDetails;
    if (detailsMap == null) return;
    final pending = targetSections
        .where(
          (s) =>
              s.status != TargetSectionStatus.added &&
              s.status != TargetSectionStatus.adding,
        )
        .toList();

    if (pending.isEmpty) return;

    final handledReplacementGroups = <String>{};
    for (final item in pending) {
      if (!isRunning ||
          !targetSections.any((e) => e.sectionId == item.sectionId)) {
        continue;
      }

      final detail = detailsMap[item.sectionId];
      if (detail == null) {
        item.status = TargetSectionStatus.failed;
        item.message = 'Section is not present in the realtime Connect data';
        notifyListeners();
        continue;
      }
      final currentCap = detail.capacity;
      final currentConsumed = detail.consumedSeat;
      final remaining = currentCap - currentConsumed;

      final replacementGroup = item.replacement?.groupKey;
      if (replacementGroup != null &&
          !handledReplacementGroups.add(replacementGroup)) {
        continue;
      }

      TargetSectionItem candidate = item;
      if (replacementGroup != null) {
        final alternatives = pending
            .where((entry) => entry.replacement?.groupKey == replacementGroup)
            .toList();
        final available = alternatives.where((entry) {
          final current = detailsMap[entry.sectionId];
          return current != null && current.capacity - current.consumedSeat > 0;
        });
        if (available.isNotEmpty) candidate = available.first;
      }

      if (candidate.sectionId != item.sectionId) {
        await _attemptSection(candidate, detailsMap, runGeneration);
        continue;
      }

      if (remaining <= 0) {
        item.status = TargetSectionStatus.skippedZeroSeats;
        item.message = null;
        notifyListeners();
        continue;
      }

      await _attemptSection(item, detailsMap, runGeneration);
    }
  }

  Future<void> _attemptSection(
    TargetSectionItem item,
    Map<int, SeatStatusDetailsResponse> detailsMap,
    int runGeneration,
  ) async {
    final detail = detailsMap[item.sectionId];
    if (detail == null) return;
    final remaining = detail.capacity - detail.consumedSeat;
    if (remaining <= 0) return;

    item.status = TargetSectionStatus.adding;
    item.lastAttempt = DateTime.now();
    item.message =
        '$remaining seat${remaining == 1 ? '' : 's'} available! Adding...';
    addLog(
      'Seat opened: ${item.courseCode} Sec ${item.sectionName} ($remaining seats). Attempting add...',
    );
    notifyListeners();

    try {
      var replacement = item.replacement;
      if (replacement == null) {
        if (enrolledSections.isEmpty &&
            portfolioId != null &&
            publicKey != null) {
          try {
            enrolledSections = await _service.fetchAdvisedSections(
              portfolioId!,
              phase: phase,
              publicKey: publicKey!,
            );
          } catch (_) {}
        }
        final existing = enrolledSections
            .cast<AdvisingSectionRecord?>()
            .firstWhere(
              (entry) =>
                  entry != null &&
                  entry.sectionId != item.sectionId &&
                  entry.courseCode.trim().toUpperCase() ==
                      item.courseCode.trim().toUpperCase(),
              orElse: () => null,
            );
        if (existing != null) {
          replacement = AdvisingReplacementSource(
            sectionId: existing.sectionId,
            courseCode: existing.courseCode,
            sectionName: existing.sectionName,
          );
        }
      }

      var sourceWasDropped = false;
      if (replacement != null && replacement.sectionId > 0) {
        addLog(
          'Dropping ${replacement.courseCode} Sec '
          '${replacement.sectionName} for replacement',
        );
        try {
          sourceWasDropped = await _dropConfirmed(replacement.sectionId);
        } catch (_) {}
      }

      try {
        await _addConfirmed(item.sectionId);
      } catch (_) {
        if (sourceWasDropped &&
            replacement != null &&
            replacement.sectionId > 0) {
          await _restoreReplacementSource(replacement);
        }
        rethrow;
      }

      if (!targetSections.any((e) => e.sectionId == item.sectionId)) {
        return;
      }

      await _recordSuccess(item, replacement: replacement);
      await _refreshEnrolledAfterMutation();
    } catch (e) {
      if (!targetSections.any((e) => e.sectionId == item.sectionId)) {
        return;
      }
      item.status = TargetSectionStatus.failed;
      final message = advisingErrorMessage(e);
      item.message = 'Error: $message';
      addLog('Error adding ${item.courseCode}: $message');
      alert(
        'Section Not Added',
        'Could not add ${item.courseCode} Sec ${item.sectionName}: $message',
      );
    }
    notifyListeners();
    clearCompletedQueue();
  }

  Future<bool> _dropConfirmed(int sectionId) async {
    try {
      await awaitConnectResult(
        'PRE_ADV_MODIFY_STATUS',
        'DROPPED',
        () => _service.dropSection(
          portfolioId: portfolioId!,
          sectionId: sectionId,
          publicKey: publicKey!,
          phase: phase,
        ),
      );
      return true;
    } on TimeoutException {
      return !await _isEnrolled(sectionId);
    }
  }

  Future<void> _addConfirmed(int sectionId) async {
    try {
      await awaitConnectResult(
        'PRE_ADV_MODIFY_STATUS',
        'ADDED',
        () => _service.addSection(
          portfolioId: portfolioId!,
          sectionId: sectionId,
          publicKey: publicKey!,
          phase: phase,
        ),
      );
    } on TimeoutException {
      if (!await _isEnrolled(sectionId)) {
        throw StateError('Connect did not confirm the new enrollment');
      }
    }
  }

  Future<bool> _isEnrolled(int sectionId) async {
    final enrolled = await _service.fetchAdvisedSections(
      portfolioId!,
      phase: phase,
      publicKey: publicKey!,
    );
    return enrolled.any((entry) => entry.sectionId == sectionId);
  }

  Future<void> _recordSuccess(
    TargetSectionItem item, {
    AdvisingReplacementSource? replacement,
  }) async {
    final rep = item.replacement ?? replacement;
    if (rep == null) {
      item.status = TargetSectionStatus.added;
      item.message = 'Successfully added!';
      addLog('Success: ${item.courseCode} Sec ${item.sectionName} enrolled');
      alert(
        'Section Added',
        '${item.courseCode} Sec ${item.sectionName} is now enrolled.',
      );
    } else {
      await _completeReplacement(item, rep);
    }
  }

  Future<void> _refreshEnrolledAfterMutation() async {
    final refreshEnrolled = onSectionAdded;
    if (refreshEnrolled == null) return;
    try {
      await refreshEnrolled();
    } catch (error) {
      addLog('Enrolled list refresh failed: $error');
    }
  }

  Future<void> _completeReplacement(
    TargetSectionItem item, [
    AdvisingReplacementSource? replacement,
  ]) async {
    final rep = replacement ?? item.replacement!;
    addLog(
      'Success: ${rep.courseCode} Sec ${rep.sectionName} '
      'replaced with ${item.courseCode} Sec ${item.sectionName}',
    );
    alert(
      'Section Replaced',
      '${rep.courseCode} Sec ${rep.sectionName} is now '
          '${item.courseCode} Sec ${item.sectionName}.',
    );
    targetSections.removeWhere(
      (entry) =>
          entry.sectionId == item.sectionId ||
          entry.replacement?.groupKey == rep.groupKey,
    );
    onReplacementCompleted?.call();
    if (targetSections.isEmpty) {
      stop(reason: 'All planned sections are enrolled.');
    }
    notifyListeners();
  }

  Future<void> _restoreReplacementSource(
    AdvisingReplacementSource replacement,
  ) async {
    addLog(
      'Add failed; restoring ${replacement.courseCode} '
      'Sec ${replacement.sectionName}',
    );
    try {
      await _addConfirmed(replacement.sectionId);
      addLog(
        'Restored ${replacement.courseCode} Sec ${replacement.sectionName}',
      );
    } catch (error) {
      final message =
          'Could not restore ${replacement.courseCode} Sec '
          '${replacement.sectionName}: ${advisingErrorMessage(error)}';
      addLog('URGENT: $message');
      alert('Action Needed', '$message. Add it back on Connect now.');
    }
  }

  @override
  void dispose() {
    _stopSeats();
    super.dispose();
  }
}
