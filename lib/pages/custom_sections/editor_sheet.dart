import 'package:material_ui/material_ui.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:preconnect/model/custom_schedule.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/pages/custom_sections/schedules_shared.dart';
import 'package:preconnect/tools/ramadan.dart';

Future<CustomSchedulesDraft?> showCustomSchedulesEditorSheet(
  BuildContext context, {
  required CustomSchedule? item,
  required List<CustomSchedulesCourseOption> courseOptions,
  CustomSchedulesSetAlarmCallback? onSetAlarm,
  CustomSchedulesDeleteCallback? onDelete,
  CustomSchedulesToggleDoneCallback? onToggleDone,
}) async {
  final isRamadan = await RamadanTiming.isRamadan();
  if (!context.mounted) return null;
  var titleValue = item?.title.trim().isNotEmpty == true
      ? personalSchedulesNormalizeTitle(item!.title.trim())
      : '';
  final courseCodeValueText = item?.courseCode ?? '';
  final sectionNameValueText = item?.sectionName ?? '';
  var notesValue = item?.notes ?? '';
  var titleFieldVersion = 0;
  var kind = item != null && item.kind.isNotEmpty ? item.kind : 'quiz';
  final existingStartTime = item?.startTime.toLocal();
  final existingEndTime = item?.endTime?.toLocal();
  final existingReminderAt = item?.reminderAt?.toLocal();
  var startTime =
      existingStartTime ?? DateTime.now().add(const Duration(days: 1));
  var endTime = existingEndTime;
  var reminderMinutesBefore = existingReminderAt == null
      ? 60
      : startTime.difference(existingReminderAt).inMinutes;
  if (reminderMinutesBefore < 5) {
    reminderMinutesBefore = 5;
  }
  var isDone = item?.isDone ?? false;

  final availableCourseOptions = personalSchedulesCourseOptionsForDropdown(
    courseOptions: courseOptions,
    item: item,
  );
  final initialCourseCode = item?.courseCode.trim().toUpperCase();
  final initialSectionName = item?.sectionName.trim() ?? '';
  CustomSchedulesCourseOption? selectedCourseOption =
      initialCourseCode != null && initialCourseCode.isNotEmpty
      ? personalSchedulesFindCourseOption(
          availableCourseOptions,
          initialCourseCode,
          preferredSectionName: initialSectionName,
        )
      : null;
  selectedCourseOption ??= personalSchedulesSelectDefaultCourseOption(
    availableCourseOptions,
    isRamadan: isRamadan,
  );

  String editableTitleSuffix(
    String rawTitle, {
    required String courseCode,
    required String sectionName,
  }) {
    final normalizedCode = courseCode.trim().toUpperCase();
    final normalizedSection = sectionName.trim();
    final tokens = rawTitle
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();

    while (tokens.isNotEmpty) {
      final first = tokens.first;
      if (normalizedCode.isNotEmpty && first.toUpperCase() == normalizedCode) {
        tokens.removeAt(0);
        continue;
      }
      if (normalizedSection.isNotEmpty && first == normalizedSection) {
        tokens.removeAt(0);
        continue;
      }
      break;
    }

    return tokens.join(' ').trim();
  }

  void applyDefaultClassScheduleTimes() {
    final courseOption = selectedCourseOption;
    if (courseOption == null || courseOption.classSchedules.isEmpty) return;
    final occurrence = personalSchedulesDefaultOccurrenceForOption(
      courseOption,
      isRamadan: isRamadan,
    );
    if (occurrence == null) return;
    startTime = occurrence.startTime;
    endTime = occurrence.endTime;
  }

  if (item == null) {
    applyDefaultClassScheduleTimes();
  }

  var resolvedSectionName = personalSchedulesResolveSectionName(
    courseCode:
        selectedCourseOption?.courseCode.trim().toUpperCase() ??
        initialCourseCode ??
        courseCodeValueText.trim().toUpperCase(),
    sectionName: selectedCourseOption?.sectionName.trim().isNotEmpty == true
        ? selectedCourseOption!.sectionName.trim()
        : initialSectionName,
    title: item?.title.trim() ?? '',
    courseOptions: availableCourseOptions,
  );

  titleValue = item?.title.trim().isNotEmpty == true
      ? editableTitleSuffix(
          item!.title.trim(),
          courseCode:
              selectedCourseOption?.courseCode.trim().toUpperCase() ??
              item.courseCode.trim().toUpperCase(),
          sectionName: resolvedSectionName.isNotEmpty
              ? resolvedSectionName
              : sectionNameValueText.trim(),
        )
      : personalSchedulesKindLabel(kind);

  String courseCodeValue() {
    if (courseOptions.isNotEmpty) {
      return selectedCourseOption?.courseCode.trim().toUpperCase() ?? '';
    }
    return courseCodeValueText.trim().toUpperCase();
  }

  String fixedCourseCode() {
    return courseCodeValue();
  }

  String fixedSectionName() {
    if (personalSchedulesHasUsableSectionLabel(resolvedSectionName)) {
      return resolvedSectionName.trim();
    }
    final fallback = sectionNameValueText.trim();
    if (personalSchedulesHasUsableSectionLabel(fallback)) return fallback;
    return personalSchedulesResolveSectionName(
      courseCode: fixedCourseCode(),
      sectionName: fallback,
      title: item?.title.trim() ?? '',
      courseOptions: availableCourseOptions,
    );
  }

  final liveTitle = ValueNotifier<String>(
    item == null
        ? 'Add ${personalSchedulesKindLabel(kind)}'
        : 'Edit ${personalSchedulesKindLabel(kind)}',
  );

  void syncLiveTitle() {
    liveTitle.value = item == null
        ? 'Add ${personalSchedulesKindLabel(kind)}'
        : 'Edit ${personalSchedulesKindLabel(kind)}';
  }

  final result = await showAppBottomSheet<CustomSchedulesDraft>(
    context,
    title: item == null
        ? 'Add ${personalSchedulesKindLabel(kind)}'
        : 'Edit ${personalSchedulesKindLabel(kind)}',
    liveTitle: liveTitle,
    initialChildSize: 0.88,
    builder: (sheetContext, textPrimary, textSecondary) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<bool> pickDueDate() async {
            final picked = await showAppDatePicker(
              context,
              initialDate: startTime,
              dayCount: 30,
            );
            if (picked == null || !context.mounted) return false;
            setState(() {
              startTime = DateTime(
                picked.year,
                picked.month,
                picked.day,
                startTime.hour,
                startTime.minute,
              );
              if (endTime != null) {
                endTime = DateTime(
                  picked.year,
                  picked.month,
                  picked.day,
                  endTime!.hour,
                  endTime!.minute,
                );
              }
            });
            return true;
          }

          Future<bool> pickStartTime() async {
            final picked = await showAppTimePicker(
              context,
              initialTime: TimeOfDay.fromDateTime(startTime),
            );
            if (picked == null || !context.mounted) return false;
            setState(() {
              startTime = DateTime(
                startTime.year,
                startTime.month,
                startTime.day,
                picked.hour,
                picked.minute,
              );
              if (endTime != null && endTime!.isBefore(startTime)) {
                endTime = startTime.add(const Duration(hours: 1));
              }
            });
            return true;
          }

          Future<bool> pickEndTime() async {
            final initial = endTime ?? startTime.add(const Duration(hours: 1));
            final picked = await showAppTimePicker(
              context,
              initialTime: TimeOfDay.fromDateTime(initial),
            );
            if (picked == null || !context.mounted) return false;
            final nextEndAt = DateTime(
              startTime.year,
              startTime.month,
              startTime.day,
              picked.hour,
              picked.minute,
            );
            if (nextEndAt.isBefore(startTime)) {
              showAppBanner('End time must be after start time');
              return false;
            }
            setState(() {
              endTime = nextEndAt;
            });
            return true;
          }

          Future<void> pickTitleTemplate() async {
            final template =
                await showAppSelectSheet<CustomSchedulesTitleTemplate>(
                  context,
                  title: 'Title Template',
                  options:
                      personalSchedulesTitleTemplates(
                            courseOptions: courseOptions,
                            item: item,
                          )
                          .map(
                            (template) =>
                                AppSelectOption<CustomSchedulesTitleTemplate>(
                                  value: template,
                                  label: personalSchedulesTitleTemplateLabel(
                                    template,
                                  ),
                                  showLeadingIcon: false,
                                ),
                          )
                          .toList(),
                  selectedValue: personalSchedulesCurrentTemplateBySelection(
                    courseOptions: courseOptions,
                    item: item,
                    selectedCourseOption: selectedCourseOption,
                    resolvedSectionName: resolvedSectionName,
                    kind: kind,
                  ),
                );
            if (template == null || !context.mounted) return;
            setState(() {
              selectedCourseOption = template.courseOption;
              resolvedSectionName = template.sectionName;
              kind = template.kind;
              titleValue = personalSchedulesKindLabel(template.kind);
              if (item == null) {
                final occurrence = personalSchedulesDefaultOccurrenceForOption(
                  template.courseOption,
                  isRamadan: isRamadan,
                );
                if (occurrence != null) {
                  startTime = occurrence.startTime;
                  endTime = occurrence.endTime;
                }
              }
              titleFieldVersion++;
              syncLiveTitle();
            });
          }

          void save() {
            if (endTime != null && endTime!.isBefore(startTime)) {
              showAppBanner('End time must be after start time');
              return;
            }
            final reminderAt = startTime.subtract(
              Duration(minutes: reminderMinutesBefore),
            );
            final courseCode = fixedCourseCode();
            final sectionName = fixedSectionName();
            final titleSuffix =
                editableTitleSuffix(
                  titleValue,
                  courseCode: courseCode,
                  sectionName: sectionName,
                ).trim().isEmpty
                ? personalSchedulesKindLabel(kind)
                : editableTitleSuffix(
                    titleValue,
                    courseCode: courseCode,
                    sectionName: sectionName,
                  );
            final title = personalSchedulesComposeTitle(
              courseCode: courseCode,
              sectionName: sectionName,
              suffix: titleSuffix,
            );
            if (courseCode.isEmpty) {
              showAppBanner('Select a course');
              return;
            }
            if (sectionName.isEmpty) {
              showAppBanner('Select a section');
              return;
            }
            Navigator.of(context).pop((
              kind: kind,
              title: title,
              courseCode: courseCode,
              sectionName: sectionName,
              startTime: startTime,
              endTime: endTime,
              useReminder: true,
              reminderAt: reminderAt,
              notes: notesValue.trim(),
              isDone: isDone,
            ));
          }

          Future<void> deleteItem() async {
            if (onDelete == null) return;
            Navigator.of(context).pop();
            await onDelete();
          }

          Future<void> toggleDoneStatus() async {
            if (onToggleDone == null) return;
            final nextDone = !isDone;
            setState(() {
              isDone = nextDone;
            });
            Navigator.of(context).pop();
            await onToggleDone(nextDone);
          }

          void decreaseReminderMinutes() {
            setState(() {
              if (reminderMinutesBefore > 5) {
                reminderMinutesBefore -= 5;
              }
            });
          }

          void increaseReminderMinutes() {
            setState(() {
              reminderMinutesBefore += 5;
            });
          }

          return ListView(
            controller: bottomSheetScrollController(context),
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.only(top: 10, bottom: 24),
            children: [
              TextFormField(
                key: ValueKey(
                  'my_title_${titleFieldVersion}_${fixedCourseCode()}_${fixedSectionName()}',
                ),
                initialValue: titleValue,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                spellCheckConfiguration: appSpellCheck,
                textAlignVertical: TextAlignVertical.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  height: 1,
                  color: AppPalette.textPrimary(context),
                ),
                onChanged: (value) {
                  titleValue = value;
                  setState(() {});
                },
                decoration: appInputDecoration(
                  context,
                  labelText: 'Title',
                  prefixText:
                      '${fixedCourseCode().isEmpty ? 'Select course' : fixedCourseCode()} ',
                  prefixStyle: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1,
                    color: AppPalette.textSecondary(context),
                  ),
                  isDense: false,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 18,
                  ),
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: 0,
                    minHeight: 0,
                  ),
                  suffixIcon: AppActionButton(
                    onPressed: pickTitleTemplate,
                    label: 'Choose',
                    outlined: false,
                    borderRadius: 10,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
              const Gap(12),
              SizedBox(
                width: double.infinity,
                child: AppActionButton(
                  onPressed: pickDueDate,
                  label: AppTime.formatDayMonthYear(startTime),
                  borderRadius: 14,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
              const Gap(8),
              Row(
                children: [
                  Expanded(
                    child: AppActionButton(
                      onPressed: pickStartTime,
                      label: 'Start ${DateFormat('hh:mm a').format(startTime)}',
                      borderRadius: 14,
                    ),
                  ),
                  const Gap(8),
                  Expanded(
                    child: AppActionButton(
                      onPressed: pickEndTime,
                      label: endTime == null
                          ? 'End'
                          : 'End ${DateFormat('hh:mm a').format(endTime!)}',
                      borderRadius: 14,
                    ),
                  ),
                ],
              ),
              const Gap(8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppGlass.enabled ? AppGlass.fill(context) : null,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppGlass.enabled
                        ? AppGlass.rim(context)
                        : AppPalette.primary.withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  children: [
                    InkWell(
                      onTap: reminderMinutesBefore > 5
                          ? decreaseReminderMinutes
                          : null,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: AppIcon(
                          Icons.remove,
                          size: 18,
                          color: reminderMinutesBefore > 5
                              ? AppPalette.primary
                              : AppPalette.textSecondary(
                                  context,
                                ).withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: Column(
                          children: [
                            Text(
                              '$reminderMinutesBefore min before',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppPalette.textPrimary(context),
                              ),
                            ),
                            const Gap(2),
                            Text(
                              DateFormat('dd MMMM yyyy, hh:mm a').format(
                                startTime.subtract(
                                  Duration(minutes: reminderMinutesBefore),
                                ),
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: AppPalette.textSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: increaseReminderMinutes,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Colors.transparent,
                        ),
                        child: const AppIcon(
                          Icons.add,
                          size: 18,
                          color: AppPalette.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Gap(8),
              SizedBox(
                width: double.infinity,
                child: AppActionButton(
                  onPressed: () async {
                    final reminderAt = startTime.subtract(
                      Duration(minutes: reminderMinutesBefore),
                    );
                    final courseCode = courseCodeValue();
                    final title = titleValue.trim().isEmpty
                        ? personalSchedulesGeneratedTitle(
                            kind: kind,
                            selectedCourseOption: selectedCourseOption,
                            courseOptions: courseOptions,
                            item: item,
                            courseCode: courseCode,
                          )
                        : titleValue.trim();
                    if (courseCode.isEmpty) {
                      showAppBanner('Select a course');
                      return;
                    }
                    if (onSetAlarm == null) {
                      showAppBanner('Alarm action unavailable.');
                      return;
                    }
                    await onSetAlarm(
                      courseCode: courseCode,
                      title: title,
                      reminderAt: reminderAt,
                    );
                  },
                  icon: Icons.notifications_active,
                  label: 'Set Alarm',
                  borderRadius: 12,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              ),
              const Gap(12),
              TextFormField(
                initialValue: notesValue,
                onChanged: (value) => notesValue = value,
                minLines: 2,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                spellCheckConfiguration: appSpellCheck,
                maxLength: 500,
                style: TextStyle(
                  color: AppPalette.textPrimary(context),
                  fontSize: 14,
                ),
                decoration: appInputDecoration(
                  context,
                  labelText: 'Write your notes...',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                ),
              ),
              const Gap(16),
              SizedBox(
                width: double.infinity,
                child: AppActionButton(
                  onPressed: save,
                  icon: Icons.save_rounded,
                  label: 'Save',
                  borderRadius: 12,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              ),
              if (item != null) ...[
                const Gap(12),
                SizedBox(
                  width: double.infinity,
                  child: AppActionButton(
                    onPressed: toggleDoneStatus,
                    icon: isDone
                        ? Icons.schedule_rounded
                        : Icons.check_circle_outline_rounded,
                    label: isDone ? 'Mark as Pending' : 'Mark as Done',
                    borderRadius: 12,
                  ),
                ),
                const Gap(8),
                SizedBox(
                  width: double.infinity,
                  child: AppActionButton(
                    onPressed: deleteItem,
                    icon: Icons.delete_outline_rounded,
                    label: 'Delete',
                    borderRadius: 12,
                  ),
                ),
              ],
            ],
          );
        },
      );
    },
  );

  liveTitle.dispose();
  return result;
}
