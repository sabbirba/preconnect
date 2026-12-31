part of 'package:preconnect/pages/cgpa_calculator.dart';

typedef _PastCourse = ({
  String session,
  String code,
  Map<dynamic, dynamic> entry,
});

String _pastSemester(_PastCourse past) =>
    '${past.entry['semester'] ?? 'Earlier Semester'}';

class _PastMarksView extends StatelessWidget {
  const _PastMarksView({required this.past, required this.onDelete});

  final _PastCourse past;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final marks = CourseMarks.fromJson(past.entry['parts'] as List);
    final grade = past.entry['grade'];
    final title = '${past.entry['title'] ?? ''}';
    final done = marks.pending.isEmpty;
    final secondary = TextStyle(
      color: AppPalette.textSecondary(context),
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    return SheetListView(
      children: [
        Text(
          [
            if (title.isNotEmpty) displayTitle(title),
            _pastSemester(past),
          ].join(' • '),
          style: secondary,
        ),
        const Gap(12),
        AppCard(
          child: _cardTitle(
            context,
            grade == null
                ? 'No Grade'
                : done || past.entry['picked'] == true
                ? 'Grade $grade'
                : 'On Track for $grade',
            '${formatMarks(marks.total())} / ${done || !marks.hasMarks ? '100' : formatMarks(marks.gradedWeight)}',
          ),
        ),
        for (final part in marks.parts) ...[
          const Gap(12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _cardTitle(
                  context,
                  part.name,
                  part.graded == 0
                      ? '-- / ${formatMarks(part.weight)}'
                      : '${formatMarks(part.earned())} / ${formatMarks(part.gradedWeight)}',
                ),
                for (final (index, score) in part.scores.indexed) ...[
                  const Gap(6),
                  Text(
                    [
                      if (part.scores.length > 1) '${index + 1}.',
                      score.got == null
                          ? 'Not marked'
                          : '${formatMarks(score.got!)} / ${formatMarks(score.outOf)}',
                    ].join(' '),
                    style: secondary,
                  ),
                ],
              ],
            ),
          ),
        ],
        const Gap(16),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: AppControl(
            child: AppActionButton(
              onPressed: onDelete,
              icon: Icons.delete_outline_rounded,
              label: 'Delete Past Marks',
              foregroundColor: AppPalette.danger,
            ),
          ),
        ),
      ],
    );
  }
}
