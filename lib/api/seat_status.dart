import 'dart:async';
import 'dart:convert';
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/model/section_change.dart';
import 'package:preconnect/model/section_info.dart'
    show SectionFaculty, facultyLabel, scheduleMapFromJson;
import 'package:preconnect/model/seat_timetable.dart';
import 'package:flutter/foundation.dart';
import 'package:preconnect/api/repository_cache.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/semester.dart';

class _SectionFeed {
  _SectionFeed(this.url, this.cacheKey, this.label, {this.revalidate = false});

  final String url;
  final String cacheKey;
  final String label;
  final bool revalidate;
  final PreloadCache<Map<int, SeatStatusDetailsResponse>> cache =
      PreloadCache<Map<int, SeatStatusDetailsResponse>>();
  String? etag;
}

class SeatStatusService {
  static final SeatStatusService _instance = SeatStatusService._();
  factory SeatStatusService() => _instance;
  SeatStatusService._();

  final ApiClient _client = ApiClient();

  static final _SectionFeed _live = _SectionFeed(
    ApiConfig.seatStatusDataUrl,
    PreConnectStorageKeys.seatStatusCacheJson,
    'Seat Status',
  );
  static final _SectionFeed _running = _SectionFeed(
    ApiConfig.freeLabsDataUrl,
    PreConnectStorageKeys.freeLabsCacheJson,
    'Free Labs',
    revalidate: true,
  );

  Map<int, SeatStatusDetailsResponse>? get cachedDetails => _live.cache.value;

  Map<int, SeatStatusDetailsResponse>? get cachedRunningSections =>
      _running.cache.value;

  Future<Map<int, SeatStatusDetailsResponse>?> loadCachedDetails() =>
      _readCached(_live);

  Future<Map<int, SeatStatusDetailsResponse>?> _readCached(
    _SectionFeed feed,
  ) async {
    final memory = feed.cache.value;
    if (memory != null) return memory;
    final cachedJson = await RepositoryCache.instance.readString(feed.cacheKey);
    if (cachedJson == null || cachedJson.trim().isEmpty) return null;
    try {
      final parsed = await _decodeSections(cachedJson);
      return feed.cache.value ??= parsed;
    } catch (_) {
      return null;
    }
  }

  Future<T> _storedFirst<T>(
    String url,
    FutureOr<T> Function(String body) parse,
    void Function(T fresh)? onFresh,
  ) async {
    Future<String> fetch() async {
      final response = await _client.publicGet(
        url,
        acceptedStatusCodes: const <int>{200},
        cacheDuration: Duration.zero,
      );
      return response.body;
    }

    final stored = await _client.storedBody(url);
    if (stored == null) return parse(await fetch());
    final T shown;
    try {
      shown = await parse(stored);
    } catch (_) {
      return parse(await fetch());
    }
    unawaited(() async {
      try {
        final body = await fetch();
        if (body != stored) onFresh?.call(await parse(body));
      } catch (error) {
        unawaited(AppLog.write('Archive refresh failed: $url - $error'));
      }
    }());
    return shown;
  }

  Future<List<String>> fetchArchiveSemesters({
    void Function(List<String> fresh)? onFresh,
  }) {
    return _storedFirst(
      '${ApiConfig.realtimeApiBase}/archive',
      parseArchiveSemesters,
      onFresh,
    );
  }

  static List<String> parseArchiveSemesters(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! List) {
      throw const FormatException('Invalid archive semester list');
    }
    final semesters = decoded
        .map((entry) {
          final value = entry is Map ? entry['key'] : null;
          if (value is! String ||
              !RegExp(r'^(spring|summer|fall)-[0-9]{2}$').hasMatch(value)) {
            throw const FormatException('Invalid archive semester');
          }
          return value;
        })
        .toSet()
        .toList();
    const order = {'spring': 0, 'summer': 1, 'fall': 2};
    semesters.sort((a, b) {
      final year = b.split('-').last.compareTo(a.split('-').last);
      return year != 0
          ? year
          : order[b.split('-').first]!.compareTo(order[a.split('-').first]!);
    });
    return semesters;
  }

  Future<Map<int, SeatStatusDetailsResponse>> fetchArchiveSections(
    String semester, {
    void Function(Map<int, SeatStatusDetailsResponse> fresh)? onFresh,
  }) {
    return _storedFirst(
      '${ApiConfig.realtimeApiBase}/archive/${Uri.encodeComponent(semester)}',
      (body) async {
        final sections = await _parseSectionsOffThread(body);
        if (sections == null) {
          throw const FormatException('Invalid archived sections');
        }
        return sections;
      },
      (fresh) {
        if (_archives.containsKey(semester)) {
          _archives[semester] = Future.value(fresh);
        }
        onFresh?.call(fresh);
      },
    );
  }

  static final Map<String, Future<Map<int, SeatStatusDetailsResponse>>>
  _archives = <String, Future<Map<int, SeatStatusDetailsResponse>>>{};

  Map<int, SeatStatusDetailsResponse>? _countedDetails;
  int? _liveSemesterId;

  int? get liveSemesterId {
    final details = cachedDetails;
    if (details == null || details.isEmpty) return null;
    if (identical(details, _countedDetails)) return _liveSemesterId;
    final counts = <int, int>{};
    for (final detail in details.values) {
      counts.update(detail.semesterSessionId, (n) => n + 1, ifAbsent: () => 1);
    }
    _countedDetails = details;
    return _liveSemesterId = counts.entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key;
  }

  String? get liveSemesterLabel {
    final id = liveSemesterId;
    return id == null ? null : formatSemesterFromSessionIdInt(id);
  }

  Future<Map<int, SeatStatusDetailsResponse>> archiveSections(String semester) {
    return _archives[semester] ??= fetchArchiveSections(semester).catchError((
      Object error,
      StackTrace stack,
    ) {
      _archives.remove(semester);
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<Map<int, SeatStatusDetailsResponse>> sectionsForSemester(
    int semesterSessionId, {
    bool forceRefresh = false,
  }) async {
    Map<int, SeatStatusDetailsResponse> only(
      Map<int, SeatStatusDetailsResponse> all,
    ) => {
      for (final entry in all.entries)
        if (entry.value.semesterSessionId == semesterSessionId)
          entry.key: entry.value,
    };
    final running = only(await runningSections(forceRefresh: forceRefresh));
    if (running.isNotEmpty) return running;
    final live = only(await preloadData(forceRefresh: forceRefresh));
    final archive = semesterKeyFor(semesterSessionId);
    if (live.isNotEmpty || archive == null) return live;
    return only(await archiveSections(archive));
  }

  Future<Map<int, SeatStatusDetailsResponse>> fetchRealtimeSections({
    bool forceRefresh = false,
  }) {
    return _fetch(_live, forceRefresh: forceRefresh);
  }

  Future<Map<int, SeatStatusDetailsResponse>> preloadData({
    bool forceRefresh = false,
  }) => _preload(_live, forceRefresh: forceRefresh);

  Future<Map<int, SeatStatusDetailsResponse>> runningSections({
    bool forceRefresh = false,
  }) => _preload(_running, forceRefresh: forceRefresh);

  Future<Map<int, SeatStatusDetailsResponse>> _preload(
    _SectionFeed feed, {
    required bool forceRefresh,
  }) async {
    if (!forceRefresh) {
      final cached = await _readCached(feed);
      if (cached != null && !feed.revalidate) return cached;
    }
    return feed.cache.load(
      forceRefresh: forceRefresh,
      fetch: () async {
        try {
          return await _fetch(feed, forceRefresh: forceRefresh);
        } catch (_) {
          return await _readCached(feed) ??
              const <int, SeatStatusDetailsResponse>{};
        }
      },
    );
  }

  Future<Map<int, SeatStatusDetailsResponse>> _fetch(
    _SectionFeed feed, {
    required bool forceRefresh,
  }) async {
    final response = await _client.publicGet(
      feed.url,
      acceptedStatusCodes: const <int>{200},
      cacheDuration: forceRefresh ? Duration.zero : const Duration(seconds: 15),
    );
    final etag = response.headers['etag'];
    final current = feed.cache.value;
    if (current != null && etag != null && etag == feed.etag) {
      return current;
    }

    try {
      final parsed = await _decodeSections(response.body);

      await RepositoryCache.instance.writeString(feed.cacheKey, response.body);

      feed.cache.value = parsed;
      feed.etag = etag;
      unawaited(
        AppLog.write(
          '${feed.label}: Synced ${parsed.length} sections from API',
        ),
      );
      return parsed;
    } catch (e) {
      unawaited(
        AppLog.write(
          '${feed.label} Error: Failed to parse sections from API ($e)',
        ),
      );
      throw FormatException('Invalid JSON response from ${feed.url}: $e');
    }
  }

  static Future<Map<int, SeatStatusDetailsResponse>> _decodeSections(
    String body,
  ) async {
    return await _parseSectionsOffThread(body) ??
        const <int, SeatStatusDetailsResponse>{};
  }

  static Future<Map<int, SeatStatusDetailsResponse>?> _parseSectionsOffThread(
    String body,
  ) {
    return compute<String, Map<int, SeatStatusDetailsResponse>?>(
      _parseSectionList,
      body,
    );
  }
}

class SeatStatusDetailsResponse {
  SeatStatusDetailsResponse({
    required this.sectionId,
    required this.courseId,
    required this.courseCode,
    required this.sectionName,
    required this.courseCredit,
    required this.capacity,
    required this.consumedSeat,
    required this.semesterSessionId,
    required this.parentSectionId,
    required this.faculty,
    required this.faculties,
    required this.roomName,
    required this.roomNumber,
    required this.courseType,
    required this.academicDegree,
    required this.sectionType,
    required this.courseName,
    required this.prerequisiteCourses,
    required this.sectionSchedule,
    required this.labSectionId,
    required this.labCourseCode,
    required this.labFaculties,
    required this.labName,
    required this.labRoomName,
    required this.labSchedules,
    this.lastUpdatedAt,
    this.detailChange,
    this.seatDelta,
    this.seatTrend,
  });

  final int sectionId;
  final int courseId;
  final String courseCode;
  final String sectionName;
  final int courseCredit;
  final int capacity;
  final int consumedSeat;
  final int semesterSessionId;
  final int? parentSectionId;
  final SectionFaculty? faculty;
  final String faculties;
  final String roomName;
  final String roomNumber;
  final String courseType;
  final String academicDegree;
  final String sectionType;
  final String courseName;
  final String? prerequisiteCourses;
  final SeatStatusSchedule sectionSchedule;
  final int? labSectionId;
  final String? labCourseCode;
  final String? labFaculties;
  final String? labName;
  final String? labRoomName;
  final List<SeatStatusClassSchedule> labSchedules;
  final DateTime? lastUpdatedAt;
  final SectionChange? detailChange;
  final int? seatDelta;
  final String? seatTrend;

  factory SeatStatusDetailsResponse.fromJson(Map<String, dynamic> json) {
    final scheduleJson = scheduleMapFromJson(json['sectionSchedule']);
    final rawLabSchedules = json['labSchedules'];
    final labSchedules = rawLabSchedules is List
        ? rawLabSchedules
              .whereType<Map>()
              .map(
                (item) => SeatStatusClassSchedule.fromJson(
                  item.cast<String, dynamic>(),
                ),
              )
              .toList()
        : const <SeatStatusClassSchedule>[];

    return SeatStatusDetailsResponse(
      sectionId: _toInt(json['sectionId']),
      courseId: _toInt(json['courseId']),
      courseCode: _toString(json['courseCode']),
      sectionName: _toString(json['sectionName']),
      courseCredit: _toInt(json['courseCredit']),
      capacity: _toInt(json['capacity']),
      consumedSeat: _toInt(json['consumedSeat']),
      semesterSessionId: _toInt(json['semesterSessionId']),
      parentSectionId: _toNullableInt(json['parentSectionId']),
      faculty: SectionFaculty.tryParse(
        json['faculty'] is Map
            ? json['faculty']
            : json['faculties'] ?? json['faculty'],
      ),
      faculties: facultyLabel(json['faculties'] ?? json['faculty']),
      roomName: _toString(json['roomName']),
      roomNumber: _toString(json['roomNumber']),
      courseType: _toString(json['courseType']),
      academicDegree: _toString(json['academicDegree']),
      sectionType: _toString(json['sectionType']),
      courseName: _toString(json['courseName']),
      prerequisiteCourses: _toNullableString(json['prerequisiteCourses']),
      sectionSchedule: SeatStatusSchedule.fromJson(scheduleJson),
      labSectionId: _toNullableInt(json['labSectionId']),
      labCourseCode: _toNullableString(json['labCourseCode']),
      labFaculties: _toNullableString(json['labFaculties']),
      labName: _toNullableString(json['labName']),
      labRoomName: _toNullableString(json['labRoomName']),
      labSchedules: labSchedules,
      lastUpdatedAt: DateTime.tryParse(
        _toString(json['lastUpdatedAt']),
      )?.toLocal(),
      detailChange: SectionChange.tryParse(json['detailChange']),
      seatDelta: _toNullableInt(json['seatDelta']),
      seatTrend: _toNullableString(json['seatTrend']),
    );
  }

  int get remainingSeats => capacity - consumedSeat;

  SeatStatusDetailsResponse withSeats({required int consumed, int? total}) {
    return SeatStatusDetailsResponse(
      sectionId: sectionId,
      courseId: courseId,
      courseCode: courseCode,
      sectionName: sectionName,
      courseCredit: courseCredit,
      capacity: total ?? capacity,
      consumedSeat: consumed,
      semesterSessionId: semesterSessionId,
      parentSectionId: parentSectionId,
      faculty: faculty,
      faculties: faculties,
      roomName: roomName,
      roomNumber: roomNumber,
      courseType: courseType,
      academicDegree: academicDegree,
      sectionType: sectionType,
      courseName: courseName,
      prerequisiteCourses: prerequisiteCourses,
      sectionSchedule: sectionSchedule,
      labSectionId: labSectionId,
      labCourseCode: labCourseCode,
      labFaculties: labFaculties,
      labName: labName,
      labRoomName: labRoomName,
      labSchedules: labSchedules,
      lastUpdatedAt: lastUpdatedAt,
      detailChange: detailChange,
      seatDelta: seatDelta,
      seatTrend: seatTrend,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'sectionId': sectionId,
      'courseId': courseId,
      'courseCode': courseCode,
      'sectionName': sectionName,
      'courseCredit': courseCredit,
      'capacity': capacity,
      'consumedSeat': consumedSeat,
      'semesterSessionId': semesterSessionId,
      'parentSectionId': parentSectionId,
      'faculty': faculty?.toJson(),
      'faculties': faculties,
      'roomName': roomName,
      'roomNumber': roomNumber,
      'courseType': courseType,
      'academicDegree': academicDegree,
      'sectionType': sectionType,
      'courseName': courseName,
      'prerequisiteCourses': prerequisiteCourses,
      'sectionSchedule': sectionSchedule.toJson(),
      'labSectionId': labSectionId,
      'labCourseCode': labCourseCode,
      'labFaculties': labFaculties,
      'labName': labName,
      'labRoomName': labRoomName,
      'labSchedules': labSchedules.map((e) => e.toJson()).toList(),
      'lastUpdatedAt': lastUpdatedAt?.toUtc().toIso8601String(),
      'detailChange': detailChange?.toJson(),
      'seatDelta': seatDelta,
      'seatTrend': seatTrend,
    };
  }
}

class SeatStatusSchedule {
  SeatStatusSchedule({
    required this.classSchedules,
    this.midExamDate,
    this.midExamStartTime,
    this.midExamEndTime,
    this.finalExamDate,
    this.finalExamStartTime,
    this.finalExamEndTime,
  });

  final List<SeatStatusClassSchedule> classSchedules;
  final String? midExamDate;
  final String? midExamStartTime;
  final String? midExamEndTime;
  final String? finalExamDate;
  final String? finalExamStartTime;
  final String? finalExamEndTime;

  factory SeatStatusSchedule.fromJson(Map<String, dynamic> json) {
    final list = json['classSchedules'] as List?;
    final classSchedulesList = list != null
        ? list
              .whereType<Map>()
              .map(
                (e) =>
                    SeatStatusClassSchedule.fromJson(e.cast<String, dynamic>()),
              )
              .toList()
        : <SeatStatusClassSchedule>[];

    return SeatStatusSchedule(
      classSchedules: classSchedulesList,
      midExamDate: json['midExamDate'] as String?,
      midExamStartTime: json['midExamStartTime'] as String?,
      midExamEndTime: json['midExamEndTime'] as String?,
      finalExamDate: json['finalExamDate'] as String?,
      finalExamStartTime: json['finalExamStartTime'] as String?,
      finalExamEndTime: json['finalExamEndTime'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'classSchedules': classSchedules.map((e) => e.toJson()).toList(),
      'midExamDate': midExamDate,
      'midExamStartTime': midExamStartTime,
      'midExamEndTime': midExamEndTime,
      'finalExamDate': finalExamDate,
      'finalExamStartTime': finalExamStartTime,
      'finalExamEndTime': finalExamEndTime,
    };
  }
}

class SeatStatusClassSchedule {
  SeatStatusClassSchedule({
    required this.day,
    required this.startTime,
    required this.endTime,
  });

  final String day;
  final String startTime;
  final String endTime;

  factory SeatStatusClassSchedule.fromJson(Map<String, dynamic> json) {
    return SeatStatusClassSchedule(
      day: json['day'] as String? ?? '',
      startTime: json['startTime'] as String? ?? '',
      endTime: json['endTime'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'day': day,
      'startTime': startTime,
      'endTime': endTime,
    };
  }

  SeatTimetable toTimetable() {
    return SeatTimetable(startTime: startTime, endTime: endTime);
  }
}

int _toInt(dynamic value) {
  if (value is int) return value;
  return int.tryParse('$value') ?? 0;
}

int? _toNullableInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  return int.tryParse('$value');
}

String _toString(dynamic value) {
  if (value == null) return '';
  return '$value'.trim();
}

String? _toNullableString(dynamic value) {
  final parsed = _toString(value);
  if (parsed.isEmpty || parsed.toUpperCase() == 'NULL') return null;
  return parsed;
}

Map<int, SeatStatusDetailsResponse>? _parseSectionList(String jsonStr) {
  final decoded = jsonDecode(jsonStr);
  if (decoded is! List) return null;
  return parseSeatSectionList(decoded);
}

Map<int, SeatStatusDetailsResponse> parseSeatSectionList(List<dynamic> list) {
  final result = <int, SeatStatusDetailsResponse>{};
  for (final item in list.whereType<Map>()) {
    try {
      final parsed = SeatStatusDetailsResponse.fromJson(
        item.cast<String, dynamic>(),
      );
      result[parsed.sectionId] = parsed;
    } catch (_) {}
  }
  return result;
}
