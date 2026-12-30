import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/extra_classes.dart';
import 'package:preconnect/api/profile.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:archive/archive.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/pages/shared_widgets/code_share.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/pages/shared_widgets/online_guard.dart';

class ShareSchedulePage extends StatefulWidget {
  const ShareSchedulePage({super.key});

  @override
  State<ShareSchedulePage> createState() => _ShareSchedulePageState();
}

class _ShareSchedulePageState extends State<ShareSchedulePage>
    with RefreshBusState {
  static const int _qrPayloadVersion = 4;
  String? _base64Data;
  String? errorMessage;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCachedAndRefresh());
    bindRefreshBus(_onRefreshSignal);
  }

  @override
  void dispose() {
    unbindRefreshBus(_onRefreshSignal);
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    final reason = refreshBusReason;
    if (reason == 'auth' || reason == 'cache_cleared') {
      unawaited(_refreshIfOnline());
    }
  }

  Future<void> _refreshIfOnline({bool notify = false}) async {
    if (!await ensureOnline(notify: notify)) {
      return;
    }
    if (!mounted) return;
    await _fetchAndConvertSchedule(forceRefresh: true);
  }

  Future<void> _loadCachedAndRefresh() async {
    safeSetState(() {
      errorMessage = null;
    });

    if (kIsWeb) {
      await _fetchAndConvertSchedule();
      return;
    }

    final (cachedBase64, cachedHash, cachedVersion) = await (
      AppStorage.instance.getString(StorageKeys.qrBase64),
      AppStorage.instance.getString(StorageKeys.qrHash),
      AppStorage.instance.getInt(StorageKeys.qrPayloadVersion),
    ).all;

    if (cachedBase64 != null &&
        cachedBase64.isNotEmpty &&
        cachedVersion == _qrPayloadVersion) {
      safeSetState(() {
        _base64Data = cachedBase64;
      });
      unawaited(_refreshIfOnline(notify: false));
      return;
    }

    await _fetchAndConvertSchedule(
      cachedHash: cachedHash,
      cachedBase64: cachedBase64,
      cachedVersion: cachedVersion,
    );
  }

  Future<void> _fetchAndConvertSchedule({
    String? cachedHash,
    String? cachedBase64,
    int? cachedVersion,
    bool forceRefresh = false,
  }) async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    safeSetState(() {
      errorMessage = null;
    });

    try {
      final cachedProfile = await ProfileService().getProfile();
      final profile = forceRefresh
          ? await ProfileService().fetchProfile(fromGet: true)
          : (cachedProfile ?? await ProfileService().fetchProfile());
      final fullName = profile?['fullName'];
      final studentId = profile?['studentId'];
      final photoFilePath = profile?['photoFilePath'];
      final currentSemester = profile?['currentSemester'];
      if (fullName is! String ||
          fullName.trim().isEmpty ||
          studentId is! String ||
          studentId.trim().isEmpty) {
        throw const FormatException('Incomplete profile data');
      }

      final semesterSessionId =
          await resolveCurrentSessionSemesterIdWithRetry();
      if (semesterSessionId == null) {
        if (_base64Data == null) {
          safeSetState(() {
            errorMessage = 'No schedule data available offline.';
          });
        }
        return;
      }
      final cachedSchedule = await ScheduleService()
          .getStudentScheduleForSemester(semesterSessionId: semesterSessionId);
      final jsonString = forceRefresh
          ? await ScheduleService().fetchStudentScheduleForSemester(
              semesterSessionId: semesterSessionId,
              fromGet: true,
            )
          : (cachedSchedule ??
                await ScheduleService().fetchStudentScheduleForSemester(
                  semesterSessionId: semesterSessionId,
                ));
      if (jsonString == null || jsonString.trim().isEmpty) {
        if (_base64Data == null) {
          safeSetState(() {
            errorMessage = 'No schedule data available offline.';
          });
        }
        return;
      }

      final sections = ScheduleService().parseStudentSections(
        jsonString,
        semesterSessionId: semesterSessionId,
      );
      final extraSections = await ExtraClassesStore()
          .sectionsFor(semesterSessionId, sections)
          .catchError((_) => const <Section>[]);
      final extraJson = jsonEncode(
        extraSections.map((section) => section.toJson()).toList(),
      );

      final fingerprint = _fastHash(
        'v$_qrPayloadVersion|$studentId|$fullName|$photoFilePath|$currentSemester|$jsonString|$extraJson',
      );
      if (!forceRefresh &&
          cachedBase64 != null &&
          cachedHash == fingerprint &&
          cachedVersion == _qrPayloadVersion) {
        return;
      }

      final courses = [
        ...sections,
        ...extraSections,
      ].map((section) => section.toJson()).toList();

      final finalJson = {
        "name": fullName,
        "id": studentId,
        "photoFilePath": photoFilePath,
        "courses": courses,
        "semester": currentSemester,
      };

      final jsonStr = jsonEncode(finalJson);
      final utf8Bytes = utf8.encode(jsonStr);
      final gzipBytes = GZipEncoder().encode(utf8Bytes);
      final base64Str = base64.encode(gzipBytes);

      if (!kIsWeb) {
        await AppStorage.instance.setString(StorageKeys.qrBase64, base64Str);
        await AppStorage.instance.setString(StorageKeys.qrHash, fingerprint);
        await AppStorage.instance.setInt(
          StorageKeys.qrPayloadVersion,
          _qrPayloadVersion,
        );
      }

      safeSetState(() {
        _base64Data = base64Str;
      });
    } catch (e) {
      safeSetState(() {
        errorMessage = 'Could not create the code. Try again.';
      });
    } finally {
      _isRefreshing = false;
    }
  }

  String _fastHash(String input) {
    int hash = 5381;
    for (final codeUnit in input.codeUnits) {
      hash = ((hash << 5) + hash) ^ codeUnit;
      hash &= 0x7fffffff;
    }
    return hash.toString();
  }

  @override
  Widget build(BuildContext context) {
    if (errorMessage case final message?) {
      return AppEmptyState(message: message);
    }
    final code = _base64Data;
    if (code == null) return const _ShareScheduleLoadingState();
    return CodeShareView(
      code: code,
      name: 'preconnect_schedule_qr',
      subject: 'Share Schedule QR',
      text:
          "Scan my schedule QR to import in PreConnect's Friends Schedule.\n\n"
          '${ApiConfig.storeLinksText}',
    );
  }
}

class _ShareScheduleLoadingState extends StatelessWidget {
  const _ShareScheduleLoadingState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: SizedBox(
          width: 28,
          height: 28,
          child: AppSpinner(size: 28, strokeWidth: 2.6),
        ),
      ),
    );
  }
}
