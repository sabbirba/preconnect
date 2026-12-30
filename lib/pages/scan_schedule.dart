import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/friend_store.dart';
import 'package:preconnect/model/friend_schedule.dart';
import 'package:preconnect/pages/friend_sections/schedule_list.dart';
import 'package:preconnect/pages/shared_widgets/code_import.dart';
import 'package:preconnect/pages/ui_kit.dart';

class ScanSchedulePage extends StatefulWidget {
  const ScanSchedulePage({
    super.key,
    required this.onCompleted,
    required this.onSaved,
  });

  final VoidCallback onCompleted;
  final VoidCallback onSaved;

  @override
  State<ScanSchedulePage> createState() => _ScanSchedulePageState();
}

class _ScanSchedulePageState extends State<ScanSchedulePage> {
  Map<String, FriendSchedule>? _added;

  Future<String?> _import(String code) async {
    try {
      final added = await FriendScheduleStore().importPayload(code);
      if (!mounted) return null;
      setState(() => _added = added);
      widget.onSaved();
      return null;
    } on FormatException {
      return 'This schedule code is not valid.';
    } catch (_) {
      return 'Could not save the schedule.';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_added case final added?) {
      return FriendsAddedView(
        added: added,
        onDone: widget.onCompleted,
        onScanAnother: () => setState(() => _added = null),
      );
    }
    return CodeImportView(onCode: _import, fileLabel: 'Friends Export');
  }
}

class FriendsAddedView extends StatelessWidget {
  const FriendsAddedView({
    super.key,
    required this.added,
    required this.onDone,
    this.onScanAnother,
  });

  final Map<String, FriendSchedule> added;
  final VoidCallback onDone;
  final VoidCallback? onScanAnother;

  @override
  Widget build(BuildContext context) {
    final onScanAnother = this.onScanAnother;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Gap(8),
        const AppIcon(
          Icons.check_circle_rounded,
          size: 56,
          color: AppPalette.accent,
        ),
        const Gap(12),
        Text(
          added.length > 1 ? 'Schedules Added' : 'Schedule Added',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const Gap(16),
        for (final entry in added.entries)
          FriendScheduleSection(
            item: FriendScheduleItem(encoded: entry.key, friend: entry.value),
          ),
        const Gap(8),
        AppActionButton.filled(
          onPressed: onDone,
          icon: Icons.check_circle_rounded,
          label: 'Done',
          backgroundColor: AppPalette.accent,
        ),
        if (onScanAnother != null) ...[
          const Gap(12),
          AppActionButton(
            onPressed: onScanAnother,
            icon: Icons.qr_code_scanner,
            label: 'Scan Another',
            outlined: true,
          ),
        ],
      ],
    );
  }
}
