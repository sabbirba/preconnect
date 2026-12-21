import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/planner_state.dart';
import 'package:preconnect/api/routine_link.dart';
import 'package:preconnect/pages/ui_kit.dart';

Future<void> showRoutineImport(BuildContext context) =>
    showAppBottomSheet<void>(
      context,
      title: 'Import routine',
      builder: (_, _, _) => const _Import(),
    );

class _Import extends StatefulWidget {
  const _Import();
  @override
  State<_Import> createState() => _ImportState();
}

class _ImportState extends State<_Import> {
  String link = '', preview = '', error = '';
  bool busy = false;
  Future<void> check() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final draft = RoutineLink.parse(link);
      final text = await draft.review();
      if (!mounted) return;
      if (text == preview && preview.isNotEmpty) {
        await PlannerController.instance.importRoutine(draft);
        if (mounted) Navigator.of(context).pop();
      } else {
        setState(() {
          if (preview.isNotEmpty) error = 'The schedule changed. Review again.';
          preview = text;
        });
      }
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          error = e.message;
          preview = '';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          error = 'Could not load or save the routine. Refresh and try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    controller: bottomSheetScrollController(context),
    padding: const EdgeInsets.all(16),
    children: [
      const Text(
        'Paste a routine link from preconnect.app/ai or the web planner. Import replaces your planner picks and keeps wishlist courses.',
      ),
      TextField(
        enabled: !busy,
        decoration: const InputDecoration(labelText: 'Routine link'),
        onChanged: (value) => setState(() {
          link = value;
          preview = '';
          error = '';
        }),
      ),
      if (preview.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(preview),
        ),
      TextButton(
        onPressed: busy ? null : check,
        child: Text(
          busy
              ? 'Checking…'
              : preview.isEmpty
              ? 'Review routine'
              : 'Replace planner selections',
        ),
      ),
      if (error.isNotEmpty)
        Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
}
