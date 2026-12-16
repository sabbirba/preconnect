import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/model/section_info.dart' as section;
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/ramadan.dart';

class ScheduleEntryCard extends StatelessWidget {
  const ScheduleEntryCard({
    super.key,
    required this.sectionName,
    required this.courseCode,
    required this.schedule,
    required this.isRamadan,
    this.roomNumber,
    this.faculties,
    this.consumedSeat,
    this.capacity,
    this.courseType,
    this.weekdays = const [],
    this.highlighted = false,
    this.highlightColor = AppPalette.primary,
    this.wrapInCard = true,
    this.onTap,
    this.trailing,
    this.singleLine = false,
    this.isDone = false,
  });

  final String? sectionName;
  final String courseCode;
  final section.ClassSchedule schedule;
  final bool isRamadan;
  final String? roomNumber;
  final String? faculties;
  final int? consumedSeat;
  final int? capacity;
  final String? courseType;
  final List<String> weekdays;
  final bool highlighted;
  final Color highlightColor;
  final bool wrapInCard;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool singleLine;
  final bool isDone;

  @override
  Widget build(BuildContext context) {
    final adjusted = RamadanTiming.adjustRange(
      schedule.startTime,
      schedule.endTime,
      isRamadan: isRamadan,
    );
    final courseTypeLabel = (courseType ?? '').trim();
    final normalizedCourseType = courseTypeLabel.isNotEmpty
        ? courseTypeLabel[0].toUpperCase() +
              courseTypeLabel.substring(1).toLowerCase()
        : '';
    final detailLabel = weekdays.isEmpty
        ? normalizedCourseType
        : weekdays.map(formatWeekdayTitle).join(' • ');
    final seats = consumedSeat == null
        ? ''
        : '($consumedSeat${(capacity ?? 0) > 0 ? '/$capacity' : ''})';
    final row = EntryRow(
      sectionName: sectionName,
      badgeColor: AppPalette.primary,
      title: courseCode.trim(),
      detail: detailLabel,
      time: formatTimeRange(adjusted.startTime, adjusted.endTime),
      room: (roomNumber ?? '').trim(),
      faculty: faculties,
      consumed: seats,
      singleLine: singleLine || this.trailing != null,
      isDone: isDone,
      detailBelow: weekdays.isNotEmpty,
    );
    final trailing = this.trailing;
    final content = trailing == null
        ? row
        : Row(
            children: [
              Expanded(child: row),
              const Gap(12),
              trailing,
            ],
          );

    if (!wrapInCard) {
      return content;
    }
    final card = AppCard(
      isHighlighted: highlighted,
      highlightColor: highlightColor,
      child: content,
    );
    if (onTap == null) {
      return card;
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: card,
      ),
    );
  }
}

class EntryRow extends StatelessWidget {
  const EntryRow({
    super.key,
    this.sectionName,
    this.badgeColor = AppPalette.primary,
    required this.title,
    required this.time,
    this.room = '',
    this.detail = '',
    this.faculty,
    this.consumed = '',
    this.singleLine = false,
    this.isDone = false,
    this.detailBelow = false,
    this.showBadge = true,
    this.detailColor,
  });

  final String? sectionName;
  final Color badgeColor;
  final String title;
  final String detail;
  final String time;
  final String room;
  final String? faculty;
  final String consumed;
  final bool singleLine;
  final bool isDone;
  final bool detailBelow;
  final bool showBadge;
  final Color? detailColor;

  @override
  Widget build(BuildContext context) {
    final facultyLabel = (faculty ?? '').trim();
    final muted = AppPalette.textSecondary(context);
    return Row(
      children: [
        if (showBadge) ...[
          SectionBadge(
            label: formatSectionBadge(sectionName),
            color: isDone ? muted : badgeColor,
          ),
          const Gap(12),
        ],
        Expanded(
          flex: 7,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (detail.isNotEmpty && !detailBelow)
                      TextSpan(
                        text: ' $detail',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: detailColor ?? muted,
                        ),
                      ),
                    if (isDone)
                      TextSpan(
                        text: ' • Done',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (detailBelow && detail.isNotEmpty) ...[
                const Gap(2),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
              ],
              const Gap(4),
              Text(
                time,
                style: TextStyle(
                  color: AppPalette.textPrimary(context),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        if ('$room$facultyLabel$consumed'.isNotEmpty) ...[
          const Gap(12),
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    room.replaceAll(', ', ',\n'),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: AppPalette.textPrimary(context),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (facultyLabel.isNotEmpty || consumed.isNotEmpty) ...[
                  const Gap(2),
                  _fit(
                    Text.rich(
                      TextSpan(
                        children: [
                          if (facultyLabel.isNotEmpty)
                            TextSpan(
                              text: facultyLabel,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.textPrimary(context),
                              ),
                            ),
                          if (consumed.isNotEmpty)
                            TextSpan(
                              text:
                                  '${facultyLabel.isEmpty ? '' : ' '}$consumed',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppPalette.textSecondary(context),
                              ),
                            ),
                        ],
                      ),
                      textAlign: TextAlign.right,
                      maxLines: singleLine ? 1 : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _fit(Widget child) => singleLine
      ? FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: child,
        )
      : child;
}
