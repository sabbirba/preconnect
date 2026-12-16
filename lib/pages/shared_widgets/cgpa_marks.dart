part of 'package:preconnect/pages/cgpa_calculator.dart';

const List<String> _markPartNames = [
  'Attendance',
  'Participation',
  'Quiz',
  'Classwork',
  'Assignment',
  'Mid',
  'Final',
  'Project',
  'Presentation',
  'Performance',
  'Research Report',
  'Term Paper',
  'Viva',
  'Lab',
  'Lab Attendance',
  'Lab Performance',
  'Lab Task',
  'Lab Assignment',
  'Lab Quiz',
  'Lab Report',
  'Lab Test',
  'Lab Final',
  kBonusPart,
];

const List<(String, String)> _marksHelp = [
  (
    'Parts',
    'Known courses already have their parts. For the rest, tap Add Part, then pick a name and what it is worth. You can change any part later. Save appears when the total is exactly 100.',
  ),
  (
    'Marks',
    'Type each mark the way you got it, like 21 out of 30. Leave it empty until you have it.',
  ),
  (
    'More Scores',
    'A quiz starts with four scores. Tap plus to add another, and the bin beside one to delete it.',
  ),
  (
    'Best Count',
    'Quizzes count the best 3 of 4. If your faculty counts more or fewer, choose how many. The highest ones are used.',
  ),
  ('Bonus', 'A Bonus part adds on top of the 100, and the total stops at 100.'),
  (
    'Grade',
    'Until every mark is in, the grade follows your marks so far. Your expected CGPA updates as you type. A grade you pick yourself stays until you change a mark.',
  ),
  (
    'Estimates Only',
    'Parts for known courses come from past course outlines, so change them if yours differ. Faculty can round or curve marks. Your marks stay on this device.',
  ),
];

Future<void> _deleteWithMarks(
  BuildContext context,
  String name,
  VoidCallback onDelete, {
  required bool asks,
}) async {
  if (!asks) {
    onDelete();
    return;
  }
  await showAppConfirmationWithActionDialog(
    context,
    icon: Icons.delete_outline_rounded,
    title: 'Delete $name?',
    message: 'This removes $name and the marks you added to it.',
    confirmLabel: 'Delete',
    confirmColor: AppPalette.danger,
    onConfirm: () async => onDelete(),
  );
}

typedef _PickName = Future<String?> Function(String? current, Set<String> used);
typedef _PickWeight = Future<String?> Function(String name, double? current);

class _AddPartButton extends StatelessWidget {
  const _AddPartButton({
    required this.marks,
    required this.onPickName,
    required this.onPickWeight,
    required this.onAdded,
  });

  final CourseMarks marks;
  final _PickName onPickName;
  final _PickWeight onPickWeight;
  final ValueChanged<CourseMarks> onAdded;

  Future<void> _add() async {
    final name = await onPickName(null, {
      for (final part in marks.parts) part.name,
    });
    if (name == null) return;
    final weight = double.tryParse(await onPickWeight(name, null) ?? '');
    if (weight != null) onAdded(marks.add(name, weight));
  }

  @override
  Widget build(BuildContext context) => AppControl(
    child: AppActionButton(
      onPressed: _add,
      icon: Icons.add_rounded,
      label: 'Add Part',
    ),
  );
}

class _PartsEditor extends StatelessWidget {
  const _PartsEditor({
    required this.marks,
    required this.onPickName,
    required this.onPickWeight,
    required this.onChanged,
    required this.onSave,
    this.onCancel,
  });

  final CourseMarks marks;
  final _PickName onPickName;
  final _PickWeight onPickWeight;
  final ValueChanged<CourseMarks> onChanged;
  final VoidCallback onSave;
  final VoidCallback? onCancel;

  Future<void> _rename(int index) async {
    final part = marks.parts[index];
    final name = await onPickName(part.name, {
      for (final other in marks.parts)
        if (other != part) other.name,
    });
    if (name != null) onChanged(marks.replace(index, part.withName(name)));
  }

  Future<void> _reweigh(int index) async {
    final part = marks.parts[index];
    final value = await onPickWeight(part.name, part.weight);
    final weight = double.tryParse(value ?? '');
    if (weight != null) {
      onChanged(marks.replace(index, part.withWeight(weight)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final left = marks.left;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _cardTitle(
                context,
                marks.addsUp
                    ? 'Ready to Save'
                    : left > 0
                    ? '${formatMarks(left)} Left'
                    : '${formatMarks(-left)} Too Many',
                '${formatMarks(marks.weight)} / 100',
              ),
              const Gap(12),
              SimpleProgressBar(
                value: (marks.weight / 100).clamp(0.0, 1.0),
                color: marks.addsUp ? AppPalette.primary : AppPalette.warning,
              ),
            ],
          ),
        ),
        const Gap(12),
        if (marks.addsUp) ...[
          AppControl(
            child: AppActionButton.filled(onPressed: onSave, label: 'Save'),
          ),
          const Gap(12),
        ],
        for (final (index, part) in marks.parts.indexed) ...[
          AppCard(
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _rename(index),
                    child: AppTitleText(
                      title: part.name,
                      size: 15,
                      maxLines: 1,
                    ),
                  ),
                ),
                const Gap(8),
                AppControl(
                  child: AppSelectChip(
                    label: 'Worth ${formatMarks(part.weight)}',
                    onTap: () => _reweigh(index),
                  ),
                ),
                const Gap(8),
                _deleteButton(
                  part.name,
                  () => _deleteWithMarks(
                    context,
                    part.name,
                    () => onChanged(marks.removePart(index)),
                    asks: part.graded > 0,
                  ),
                ),
              ],
            ),
          ),
          const Gap(12),
        ],
        _AddPartButton(
          marks: marks,
          onPickName: onPickName,
          onPickWeight: onPickWeight,
          onAdded: onChanged,
        ),
        if (onCancel != null) ...[
          const Gap(12),
          AppControl(
            child: AppActionButton(onPressed: onCancel, label: 'Cancel'),
          ),
        ],
      ],
    );
  }
}

class _MarksEditor extends StatefulWidget {
  const _MarksEditor({
    super.key,
    required this.marks,
    required this.points,
    required this.onChanged,
    required this.onPickName,
    required this.onPickWeight,
    required this.onEditParts,
  });

  final CourseMarks marks;
  final double? Function(String grade) points;
  final ValueChanged<CourseMarks> onChanged;
  final _PickName onPickName;
  final _PickWeight onPickWeight;
  final ValueChanged<CourseMarks> onEditParts;

  @override
  State<_MarksEditor> createState() => _MarksEditorState();
}

class _MarksEditorState extends State<_MarksEditor> {
  int _edits = 0;

  CourseMarks get _marks => widget.marks;

  void _reshape(CourseMarks marks) {
    _edits++;
    widget.onChanged(marks);
  }

  void _changeParts(CourseMarks next) =>
      next.addsUp ? _reshape(next) : widget.onEditParts(next);

  Future<void> _reweigh(int index) async {
    final part = _marks.parts[index];
    final value = await widget.onPickWeight(part.name, part.weight);
    final weight = double.tryParse(value ?? '');
    if (!mounted || weight == null) return;
    _changeParts(_marks.replace(index, part.withWeight(weight)));
  }

  void _deletePart(int index) {
    final part = _marks.parts[index];
    final next = _marks.removePart(index);
    _deleteWithMarks(
      context,
      part.name,
      () => _changeParts(next),
      asks: part.graded > 0,
    );
  }

  void _deleteScore(int index, int score) {
    final part = _marks.parts[index];
    _deleteWithMarks(
      context,
      '${part.name} ${score + 1}',
      () => _reshape(_marks.replace(index, part.removeScore(score))),
      asks: part.scores[score].got != null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MarksSummary(marks: _marks, points: widget.points),
        for (var i = 0; i < _marks.parts.length; i++) ...[
          Gap(i == 0 ? 16 : 12),
          _MarkPartCard(
            key: ValueKey('$_edits-$i'),
            part: _marks.parts[i],
            onReweigh: () => _reweigh(i),
            onDelete: () => _deletePart(i),
            onDeleteScore: (score) => _deleteScore(i, score),
            onChanged: (part) => widget.onChanged(_marks.replace(i, part)),
            onReshaped: (part) => _reshape(_marks.replace(i, part)),
          ),
        ],
        const Gap(12),
        _AddPartButton(
          marks: _marks,
          onPickName: widget.onPickName,
          onPickWeight: widget.onPickWeight,
          onAdded: _changeParts,
        ),
        ..._needSection(context),
      ],
    );
  }

  List<Widget> _needSection(BuildContext context) {
    final pending = _marks.pending;
    if (!_marks.hasMarks || pending.isEmpty) return const [];
    final single = pending.length == 1 ? pending.first : null;
    final rows = [
      for (final (grade, cutoff) in kGradeCutoffs)
        if (_marks.need(cutoff) case final ratio?)
          _guideRow(
            context,
            _markRange(grade),
            grade,
            single == null
                ? '${(ratio * 100 - 1e-6).ceil()}%'
                : '${formatMarks((ratio * single.$2.outOf * 2 - 1e-6).ceil() / 2)} / ${formatMarks(single.$2.outOf)}',
            rightColor: AppPalette.primary,
          ),
    ];
    if (rows.isEmpty) return const [];
    return [
      const Gap(20),
      _guideHeader(
        AppPalette.textSecondary(context),
        'Marking',
        'Grade',
        'Need in ${single?.$1.name ?? 'the Rest'}',
      ),
      ...rows,
    ];
  }
}

class _MarksSummary extends StatelessWidget {
  const _MarksSummary({required this.marks, required this.points});

  final CourseMarks marks;
  final double? Function(String grade) points;

  @override
  Widget build(BuildContext context) {
    final grade = marks.grade;
    final done = marks.hasMarks && marks.pending.isEmpty;
    final total = marks.total();
    final best = marks.total(1);
    final point = grade == null ? null : points(grade);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(
            context,
            grade == null
                ? 'No Marks Yet'
                : done
                ? 'Grade $grade'
                : 'On Track for $grade',
            '${formatMarks(total)} / ${marks.hasMarks && !done ? formatMarks(marks.gradedWeight) : '100'}',
          ),
          const Gap(12),
          MetricStrip(
            stats: [
              (title: 'Grade', value: grade ?? '--'),
              (title: 'Point', value: point?.toStringAsFixed(1) ?? '--'),
              (title: 'Best', value: gradeForMarks(best)),
              (title: 'Total', value: formatMarks(best)),
            ],
          ),
          const Gap(12),
          Row(
            children: [
              Expanded(
                child: SimpleProgressBar(
                  value: (total / 100).clamp(0.0, 1.0),
                  color: AppPalette.primary,
                ),
              ),
              const Gap(12),
              Text(
                '${formatMarks(total)}%',
                style: TextStyle(
                  color: AppPalette.textSecondary(context),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _deleteButton(String name, VoidCallback onTap) => AppGlassIconButton(
  icon: Icons.delete_outline_rounded,
  tooltip: 'Delete $name',
  color: AppPalette.danger,
  onTap: onTap,
);

class _MarkPartCard extends StatelessWidget {
  const _MarkPartCard({
    super.key,
    required this.part,
    required this.onReweigh,
    required this.onDelete,
    required this.onDeleteScore,
    required this.onChanged,
    required this.onReshaped,
  });

  final MarkPart part;
  final VoidCallback onReweigh;
  final VoidCallback onDelete;
  final ValueChanged<int> onDeleteScore;
  final ValueChanged<MarkPart> onChanged;
  final ValueChanged<MarkPart> onReshaped;

  @override
  Widget build(BuildContext context) {
    final count = part.scores.length;
    final worth = AppControl(
      child: AppSelectChip(
        label: 'Worth ${formatMarks(part.weight)}',
        onTap: onReweigh,
      ),
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: part.name,
                    children: [
                      if (part.graded > 0)
                        TextSpan(
                          text:
                              '  ${formatMarks(part.earned())} / ${formatMarks(part.gradedWeight)}',
                          style: const TextStyle(color: AppPalette.primary),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppPalette.textPrimary(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Gap(8),
              AppGlassIconButton(
                icon: Icons.add_rounded,
                tooltip: 'Add ${part.name}',
                onTap: count >= 12 ? null : () => onReshaped(part.addScore()),
              ),
              const Gap(8),
              _deleteButton(part.name, onDelete),
            ],
          ),
          const Gap(10),
          if (count == 1)
            _ScoreRow(
              name: part.name,
              leading: worth,
              score: part.scores.first,
              onChanged: (score) => onChanged(part.withScore(0, score)),
            )
          else ...[
            Row(
              children: [
                Flexible(child: worth),
                const Gap(8),
                Flexible(
                  child: AppControl(
                    child: AppSelectDropdownChip<int>(
                      label: part.counted == count
                          ? 'All $count'
                          : 'Best ${part.counted} of $count',
                      title: 'Best Count',
                      selectedValue: part.counted,
                      options: [
                        for (var n = count; n >= 1; n--)
                          AppSelectOption(
                            value: n,
                            label: n == count ? 'All $count' : 'Best $n',
                            showLeadingIcon: false,
                          ),
                      ],
                      onSelected: (value) => onReshaped(part.withBest(value)),
                    ),
                  ),
                ),
              ],
            ),
            for (var i = 0; i < count; i++) ...[
              const Gap(10),
              _ScoreRow(
                name: '${part.name} ${i + 1}',
                score: part.scores[i],
                onChanged: (score) => onChanged(part.withScore(i, score)),
                onDelete: () => onDeleteScore(i),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ScoreRow extends StatefulWidget {
  const _ScoreRow({
    required this.name,
    required this.score,
    required this.onChanged,
    this.leading,
    this.onDelete,
  });

  final String name;
  final Widget? leading;
  final MarkScore score;
  final ValueChanged<MarkScore> onChanged;
  final VoidCallback? onDelete;

  @override
  State<_ScoreRow> createState() => _ScoreRowState();
}

class _ScoreRowState extends State<_ScoreRow> {
  late final TextEditingController _got = TextEditingController(
    text: switch (widget.score.got) {
      final got? => formatMarks(got),
      null => '',
    },
  );
  late final TextEditingController _outOf = TextEditingController(
    text: widget.score.outOf <= 0 ? '' : formatMarks(widget.score.outOf),
  );

  @override
  void dispose() {
    _got.dispose();
    _outOf.dispose();
    super.dispose();
  }

  void _notify(String _) => widget.onChanged(
    MarkScore(
      got: double.tryParse(_got.text.trim()),
      outOf: double.tryParse(_outOf.text.trim()) ?? 0,
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool isError = false,
  }) => Semantics(
    label: label,
    child: SizedBox(
      width: 72,
      child: _calculatorField(
        context,
        controller,
        onChanged: _notify,
        align: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        formatters: _markFormatters,
        color: isError ? AppPalette.danger : null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final secondary = AppPalette.textSecondary(context);
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child:
                widget.leading ??
                Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: secondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
          ),
        ),
        if (widget.onDelete case final onDelete?) ...[
          _deleteButton(widget.name, onDelete),
          const Gap(8),
        ],
        _field(_got, '${widget.name} received', isError: widget.score.isOver),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            '/',
            style: TextStyle(color: secondary, fontWeight: FontWeight.w700),
          ),
        ),
        _field(_outOf, '${widget.name} out of'),
      ],
    );
  }
}
