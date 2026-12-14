import 'dart:async';
import 'dart:convert';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/json_decode.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/profile.dart';
import 'package:preconnect/api/progress.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/pages/card_section.dart';
import 'package:preconnect/pages/shared_widgets/grade_card.dart';
import 'package:preconnect/pages/profile_sections/academic_summary.dart';
import 'package:preconnect/pages/profile_sections/attendance_summary.dart';
import 'package:preconnect/pages/profile_sections/payment_graph.dart';
import 'package:preconnect/pages/profile_sections/payment_list.dart';
import 'package:preconnect/pages/profile_sections/personal_card.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/pages/shared_widgets/online_guard.dart';

class StudentProfile extends StatefulWidget {
  const StudentProfile({super.key});

  static Future<void> preload({bool forceRefresh = false}) async {
    await _StudentProfileState.preloadData(forceRefresh: forceRefresh);
  }

  @override
  State<StudentProfile> createState() => _StudentProfileState();
}

class _StudentProfileState extends State<StudentProfile>
    with SingleTickerProviderStateMixin, RefreshBusState {
  static final PreloadCache<_StudentProfileSnapshot> _snapshot =
      PreloadCache<_StudentProfileSnapshot>();
  Map<String, String?>? _profile;
  String? _photoUrl;
  List<PaymentInfo> _payments = [];
  List<AttendanceInfo> _attendances = [];
  Map<String, String?> _advising = {};
  ProgressSummary? _progressSummary;
  bool _isRefreshing = false;
  late final AnimationController _refreshController;

  @override
  void initState() {
    super.initState();
    _refreshController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    final forceRefresh = isRefreshingFrom('auth');
    if (!forceRefresh) {
      _seedCachedSnapshot();
    }
    unawaited(_warmAndBind());
    bindRefreshBus(_onRefreshSignal);
  }

  void _applySnapshot(_StudentProfileSnapshot snapshot) {
    _profile = snapshot.profile;
    _photoUrl = snapshot.photoUrl;
    _payments = snapshot.payments;
    _attendances = snapshot.attendances;
    _advising = snapshot.advising;
    _progressSummary = snapshot.progressSummary;
    _shortCodesDisplay = snapshot.shortCodesDisplay;
  }

  void _seedCachedSnapshot() {
    final snapshot = _snapshot.value;
    if (snapshot != null) {
      _applySnapshot(snapshot);
      return;
    }
    final storedProfile = ProfileService.storedProfileSync();
    final fullName = storedProfile['fullName'];
    if (fullName != null && fullName.isNotEmpty) {
      _profile = storedProfile;
      _photoUrl = ApiConfig.photoUrl(storedProfile['photoFilePath']);
    }
  }

  static Future<_StudentProfileSnapshot> preloadData({
    bool forceRefresh = false,
  }) async {
    final cached = _snapshot.value;
    if (!forceRefresh && cached != null) return cached;
    final snapshot = await (forceRefresh
        ? _loadProfileSnapshot(forceRefresh: true)
        : _snapshot.share(_loadProfileSnapshot));
    return _snapshot.value = snapshot;
  }

  @override
  void dispose() {
    _refreshController.dispose();
    unbindRefreshBus(_onRefreshSignal);
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    final reason = refreshBusReason;
    if (reason == 'student_profile') {
      return;
    }
    if (reason == 'auth') {
      setState(() {
        _profile = null;
        _photoUrl = null;
        _payments = [];
        _attendances = [];
        _advising = {};
        _progressSummary = null;
      });
      unawaited(_refreshProfile(notify: false));
      return;
    }
    if (reason == 'cache_cleared' ||
        reason == 'mercure_event' ||
        reason == 'home_dashboard') {
      unawaited(_refreshProfile(notify: false));
    }
  }

  static Future<List<dynamic>> _decodeList(String? raw) async {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = await computeJsonDecode(raw);
      if (decoded is List<dynamic>) return decoded;
      if (decoded is Map<String, dynamic>) {
        final data = decoded['data'];
        if (data is List<dynamic>) return data;
        final content = decoded['content'];
        if (content is List<dynamic>) return content;
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<PaymentInfo>> _parsePayments(String? raw) async {
    final paymentsJson = await _decodeList(raw);
    return paymentsJson
        .map<PaymentInfo?>((item) {
          try {
            return item is Map
                ? PaymentInfo.fromJson(item.cast<String, dynamic>())
                : null;
          } catch (_) {
            return null;
          }
        })
        .whereType<PaymentInfo>()
        .toList()
      ..sort(_comparePayments);
  }

  static Future<List<AttendanceInfo>> _parseAttendance(String? raw) async {
    final attendanceJson = await _decodeList(raw);
    return attendanceJson
        .map<AttendanceInfo?>((item) {
          try {
            return item is Map
                ? AttendanceInfo.fromJson(item.cast<String, dynamic>())
                : null;
          } catch (_) {
            return null;
          }
        })
        .whereType<AttendanceInfo>()
        .toList();
  }

  static int _payslipSortValue(PaymentInfo p) {
    return int.tryParse(p.payslipNumber) ?? 0;
  }

  static int _comparePayments(PaymentInfo a, PaymentInfo b) {
    final aPaid = a.paymentStatus == 'PAID';
    final bPaid = b.paymentStatus == 'PAID';
    if (aPaid != bPaid) {
      return aPaid ? 1 : -1;
    }
    if (!aPaid) {
      final dueCompare = a.dueDate.compareTo(b.dueDate);
      if (dueCompare != 0) return dueCompare;
      return _payslipSortValue(a).compareTo(_payslipSortValue(b));
    }
    return _payslipSortValue(b).compareTo(_payslipSortValue(a));
  }

  Future<void> _warmAndBind() async {
    final snapshot = await preloadData(forceRefresh: isRefreshingFrom('auth'));
    if (!mounted) return;
    setState(() => _applySnapshot(snapshot));
  }

  static Future<_StudentProfileSnapshot> _loadProfileSnapshot({
    bool forceRefresh = false,
  }) async {
    final profileFuture = () async {
      try {
        return forceRefresh
            ? await ProfileService().fetchProfile(fromGet: true)
            : await ProfileService().getProfile();
      } catch (_) {
        return null;
      }
    }();
    final paymentsFuture = () async {
      try {
        final raw = forceRefresh
            ? await PaymentService().fetchPaymentInfo(
                cacheDuration: Duration.zero,
              )
            : await PaymentService().getPaymentInfo();
        return await _parsePayments(raw);
      } catch (_) {
        return const <PaymentInfo>[];
      }
    }();
    final attendanceFuture = () async {
      try {
        final raw = forceRefresh
            ? await AttendanceService().fetchAttendanceInfo(
                cacheDuration: Duration.zero,
              )
            : await AttendanceService().getAttendanceInfo();
        return await _parseAttendance(raw);
      } catch (_) {
        return const <AttendanceInfo>[];
      }
    }();
    final advisingFuture = () async {
      try {
        return forceRefresh
            ? await AdvisingService().fetchAdvisingInfo(
                cacheDuration: Duration.zero,
              )
            : await AdvisingService().getAdvisingInfo();
      } catch (_) {
        return null;
      }
    }();
    final progressFuture = () async {
      try {
        final progress = forceRefresh
            ? await ProgressService().fetchProgress(
                cacheDuration: Duration.zero,
              )
            : await ProgressService().getProgress();
        return progress == null
            ? null
            : ProgressSummary.fromProgressInfo(progress);
      } catch (_) {
        return null;
      }
    }();

    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      profileFuture,
      paymentsFuture,
      attendanceFuture,
      advisingFuture,
      progressFuture,
    ]);

    final profile = results[0] as Map<String, String?>?;
    final payments = results[1] as List<PaymentInfo>;
    final attendances = results[2] as List<AttendanceInfo>;
    final advising = results[3] as Map<String, String?>? ?? <String, String?>{};
    final progressSummary = results[4] as ProgressSummary?;
    final photoUrl = ApiConfig.photoUrl(profile?['photoFilePath']);
    if ((photoUrl ?? '').trim().isNotEmpty) {
      unawaited(ProfileImageCache.instance.getProfileImage(photoUrl));
    }

    final rawPortfolios =
        (await AppStorage.instance.getString(StorageKeys.paymentPortfolios)) ??
        (await AppStorage.instance.getString(StorageKeys.portfolios));
    final codes = <String>[];
    if (rawPortfolios != null && rawPortfolios.isNotEmpty) {
      try {
        final List decoded = jsonDecode(rawPortfolios);
        for (final item in decoded) {
          if (item is Map) {
            final rawCode =
                (item['shortCode'] ??
                        item['departmentShortCode'] ??
                        item['programShortCode'] ??
                        item['shortName'])
                    ?.toString()
                    .trim();
            if (rawCode != null &&
                rawCode.isNotEmpty &&
                !codes.contains(rawCode)) {
              codes.add(rawCode);
            }
          }
        }
      } catch (_) {}
    }
    final shortCodesDisplay = codes.isNotEmpty
        ? codes.join(', ')
        : (profile?['shortCode'] ?? '');

    return _StudentProfileSnapshot(
      profile: profile,
      photoUrl: photoUrl,
      payments: payments,
      attendances: attendances,
      advising: advising,
      progressSummary: progressSummary,
      shortCodesDisplay: shortCodesDisplay,
    );
  }

  Future<void> _refreshProfile({bool notify = true}) async {
    if (_isRefreshing) return;
    if (!await ensureOnline(notify: notify)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _isRefreshing = true;
    });
    _refreshController.repeat();
    try {
      final snapshot = await preloadData(forceRefresh: true);
      if (!mounted) return;
      setState(() => _applySnapshot(snapshot));
      _snapshot.value = snapshot;
      RefreshBus.instance.notify(reason: 'student_profile');
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
        _refreshController
          ..stop()
          ..reset();
      }
    }
  }

  String? _shortCodesDisplay;

  @override
  Widget build(BuildContext context) {
    final isLoading = _profile == null;
    final shortCode = _shortCodesDisplay ?? _profile?['shortCode'];
    return AppPageScaffold(
      title: 'Profile',
      subtitle: 'Academic & Finance',
      icon: Icons.person_outline,
      actions: [
        AppRefreshButton(
          onPressed: () => _refreshProfile(notify: true),
          isLoading: _isRefreshing,
        ),
      ],
      body: AppRefreshList(
        onRefresh: _refreshProfile,
        children: [
          if (isLoading)
            const AppLoading()
          else
            CardSection(profile: _profile, photoUrl: _photoUrl),
          const Gap(16),
          if (!isLoading)
            AcademicSummaryCard(
              profile: _profile ?? const {},
              advising: _advising,
              progressSummary: _progressSummary,
            ),
          const Gap(16),
          if (!isLoading) ...[
            AppSectionHeader(
              title: 'Documents',
              help: const [
                (
                  'Grade Sheet',
                  'Tap Grade Sheet to download your latest transcript as a PDF from Connect.',
                ),
                (
                  'Refresh',
                  'Pull down to load your latest details from Connect.',
                ),
              ],
            ),
            const Gap(12),
            const GradeSheetCard(),
            const Gap(16),
            AppSectionHeader(
              title: 'Personal Info',
              help: const [
                ('From Connect', 'Your details as recorded in Connect.'),
                (
                  'View Only',
                  'PreConnect only shows these details and cannot change them.',
                ),
              ],
            ),
            const Gap(12),
            PersonalInfoCard(profile: _profile ?? const {}),
            const Gap(16),
            AppSectionHeader(
              title: 'Attendance',
              help: const [
                (
                  'Per Course',
                  'Each course shows classes you attended, missed and the total held.',
                ),
                ('Percentage', 'Attended classes out of total classes held.'),
                (
                  'Updates',
                  'Attendance comes from Connect and updates when faculty record it.',
                ),
              ],
            ),
            const Gap(12),
            _attendances.isEmpty
                ? const AppEmptyState(message: 'No attendance records found.')
                : AttendanceSummary(attendances: _attendances),
            const Gap(16),
            AppSectionHeader(
              title: 'Payments',
              help: const [
                (
                  'Paid vs Due',
                  'The chart compares what you have paid with what is still due.',
                ),
                (
                  'Payslips',
                  'Tap a payment to open its payslip with courses, amounts and bank accounts.',
                ),
                (
                  'From Connect',
                  'Payments update after the university records them.',
                ),
              ],
            ),
            const Gap(12),
            _payments.isEmpty
                ? const AppEmptyState(message: 'No payments found.')
                : PaymentGraph(payments: _payments, shortCode: shortCode),
            if (_payments.isNotEmpty) const Gap(12),
            if (_payments.isNotEmpty) PaymentList(payments: _payments),
            const Gap(12),
          ],
        ],
      ),
    );
  }
}

class _StudentProfileSnapshot {
  const _StudentProfileSnapshot({
    required this.profile,
    required this.photoUrl,
    required this.payments,
    required this.attendances,
    required this.advising,
    required this.progressSummary,
    required this.shortCodesDisplay,
  });

  final Map<String, String?>? profile;
  final String? photoUrl;
  final List<PaymentInfo> payments;
  final List<AttendanceInfo> attendances;
  final Map<String, String?> advising;
  final ProgressSummary? progressSummary;
  final String shortCodesDisplay;
}
