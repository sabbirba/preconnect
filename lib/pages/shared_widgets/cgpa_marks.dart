part of 'package:preconnect/pages/cgpa_calculator.dart';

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

String _aGrade(String grade) =>
    '${grade.startsWith('A') || grade == 'F' ? 'an' : 'a'} $grade';

String _needAmount(double ratio, (MarkPart, MarkScore)? single) =>
    single == null
    ? '${(ratio * 100 - 1e-6).ceil()}%'
    : '${formatMarks((ratio * single.$2.outOf * 2 - 1e-6).ceil() / 2)} / ${formatMarks(single.$2.outOf)}';

String _needLine(CourseMarks marks, String target) {
  final pending = marks.pending;
  bool reaches(double total) =>
      gradeRank(gradeForMarks(total)) <= gradeRank(target);
  if (pending.isEmpty) {
    return reaches(marks.total())
        ? 'You reached your $target target'
        : 'You missed your $target target';
  }
  if (reaches(marks.total())) return '$target is safe';
  if (!reaches(marks.total(1))) {
    return '$target is out of reach. Best possible: ${gradeForMarks(marks.total(1))}';
  }
  final ratio = marks.need(kGradeCutoffs[gradeRank(target)].$2) ?? 0;
  final single = pending.length == 1 ? pending.first : null;
  final amount = _needAmount(ratio, single);
  return single == null
      ? 'For ${_aGrade(target)}: about $amount in the rest'
      : 'For ${_aGrade(target)}: $amount in ${single.$1.name}';
}

(String, String?) _courseStatus(_CurrentCourseDraft draft) {
  final marks = draft.marks;
  final detail = marks != null && marks.hasMarks && marks.addsUp
      ? _needLine(marks, draft.target)
      : null;
  if (draft.gradePicked) return ('You picked ${draft.grade}', detail);
  if (marks == null || !marks.hasMarks) {
    return ('Counted as ${draft.grade} until you add marks', null);
  }
  final grade = marks.grade;
  if (grade == null) {
    return ('Counted as ${draft.grade} until the parts add up to 100', null);
  }
  return marks.pending.isEmpty
      ? ('All marks in: $grade', detail)
      : ('On track for $grade', detail);
}

bool _isTight(BuildContext context, double width) =>
    width < 30 * MediaQuery.textScalerOf(context).scale(10);

Widget _step(BuildContext context, String title, [String? hint]) => Padding(
  padding: const EdgeInsets.only(top: 20, bottom: 10),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AppSectionTitle(title: title),
      if (hint != null) ...[
        const Gap(2),
        Text(
          hint,
          style: TextStyle(
            color: AppPalette.textSecondary(context),
            fontSize: 12,
          ),
        ),
      ],
    ],
  ),
);

class _PartsList extends StatelessWidget {
  const _PartsList({
    required this.marks,
    required this.onReweigh,
    required this.onDelete,
    this.onRename,
  });

  final CourseMarks marks;
  final ValueChanged<int> onReweigh;
  final ValueChanged<int> onDelete;
  final ValueChanged<int>? onRename;

  Widget _row(BuildContext context, int index, MarkPart part) {
    final name = InkWell(
      onTap: onRename == null ? null : () => onRename!(index),
      child: AppTitleText(title: part.name, maxLines: 2),
    );
    final controls = [
      AppControl(
        child: AppSelectChip(
          label: 'Worth ${formatMarks(part.weight)}',
          onTap: () => onReweigh(index),
        ),
      ),
      const Gap(8),
      _deleteButton(part.name, () => onDelete(index)),
    ];
    return LayoutBuilder(
      builder: (context, constraints) => _isTight(context, constraints.maxWidth)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                name,
                const Gap(6),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 6,
                  children: controls,
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: name),
                const Gap(8),
                ...controls,
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, part) in marks.parts.indexed) ...[
          if (index > 0) const Gap(8),
          _row(context, index, part),
        ],
      ],
    ),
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

  void _delete(BuildContext context, int index) {
    final part = marks.parts[index];
    _deleteWithMarks(
      context,
      part.name,
      () => onChanged(marks.removePart(index)),
      asks: part.graded > 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = marks.left;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _step(context, '1. What Counts', 'Parts and what each is worth'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                marks.addsUp
                    ? 'Adds up to 100. Save to go on.'
                    : left > 0
                    ? 'Add ${formatMarks(left)} more to reach 100'
                    : 'Take ${formatMarks(-left)} off to reach 100',
                style: TextStyle(
                  color: AppPalette.textPrimary(context),
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Gap(12),
              Row(
                children: [
                  Expanded(
                    child: SimpleProgressBar(
                      value: (marks.weight / 100).clamp(0.0, 1.0),
                      color: marks.addsUp
                          ? AppPalette.primary
                          : AppPalette.warning,
                    ),
                  ),
                  const Gap(12),
                  Text(
                    '${formatMarks(marks.weight)} / 100',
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
        ),
        const Gap(12),
        if (marks.addsUp) ...[
          AppControl(
            child: AppActionButton.filled(onPressed: onSave, label: 'Save'),
          ),
          const Gap(12),
        ],
        if (marks.parts.isNotEmpty) ...[
          _PartsList(
            marks: marks,
            onRename: _rename,
            onReweigh: _reweigh,
            onDelete: (index) => _delete(context, index),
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
        _step(
          context,
          '2. Your Marks',
          'These show once step 1 adds up to 100',
        ),
        _step(context, '3. What You Need'),
      ],
    );
  }
}

class _MarksEditor extends StatefulWidget {
  const _MarksEditor({
    super.key,
    required this.marks,
    required this.target,
    required this.points,
    required this.onChanged,
    required this.onPickName,
    required this.onPickWeight,
    required this.onEditParts,
    required this.onTarget,
  });

  final CourseMarks marks;
  final String target;
  final ValueChanged<String> onTarget;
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
        _step(context, '1. What Counts', 'Parts and what each is worth'),
        _PartsList(marks: _marks, onReweigh: _reweigh, onDelete: _deletePart),
        const Gap(12),
        _AddPartButton(
          marks: _marks,
          onPickName: widget.onPickName,
          onPickWeight: widget.onPickWeight,
          onAdded: _changeParts,
        ),
        _step(context, '2. Your Marks', 'Leave blank until you get it'),
        for (var i = 0; i < _marks.parts.length; i++) ...[
          if (i > 0) const Gap(12),
          _MarkPartCard(
            key: ValueKey('$_edits-$i'),
            part: _marks.parts[i],
            onDeleteScore: (score) => _deleteScore(i, score),
            onChanged: (part) => widget.onChanged(_marks.replace(i, part)),
            onReshaped: (part) => _reshape(_marks.replace(i, part)),
          ),
        ],
        _step(context, '3. What You Need'),
        ..._needSection(context),
      ],
    );
  }

  List<Widget> _needSection(BuildContext context) {
    final pending = _marks.pending;
    final single = pending.length == 1 ? pending.first : null;
    final rows = [
      if (_marks.hasMarks && pending.isNotEmpty)
        for (final (grade, cutoff) in kGradeCutoffs)
          if (grade != widget.target)
            if (_marks.need(cutoff) case final ratio?)
              _guideRow(
                context,
                _markRange(grade),
                grade,
                _needAmount(ratio, single),
                rightColor: AppPalette.primary,
              ),
    ];
    return [
      AppCard(
        isHighlighted: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                const AppTitleText(title: 'Your Target', size: 15),
                AppControl(
                  child: AppSelectDropdownChip<String>(
                    label: widget.target,
                    title: 'Target Grade',
                    selectedValue: widget.target,
                    options: [
                      for (final grade in kTargetGrades)
                        AppSelectOption(
                          value: grade,
                          label: grade,
                          showLeadingIcon: false,
                        ),
                    ],
                    onSelected: widget.onTarget,
                  ),
                ),
              ],
            ),
            const Gap(10),
            Text(
              _needLine(_marks, widget.target),
              style: TextStyle(
                color: AppPalette.textPrimary(context),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      if (rows.isNotEmpty) ...[
        const Gap(16),
        _guideHeader(
          AppPalette.textSecondary(context),
          'Marking',
          'Grade',
          'Need in ${single?.$1.name ?? 'the Rest'}',
        ),
        ...rows,
      ],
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
              (title: 'Max', value: formatMarks(best)),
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
    required this.onDeleteScore,
    required this.onChanged,
    required this.onReshaped,
  });

  final MarkPart part;
  final ValueChanged<int> onDeleteScore;
  final ValueChanged<MarkPart> onChanged;
  final ValueChanged<MarkPart> onReshaped;

  @override
  Widget build(BuildContext context) {
    final count = part.scores.length;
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
                  maxLines: 2,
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
            ],
          ),
          const Gap(10),
          if (count > 1) ...[
            Align(
              alignment: Alignment.centerLeft,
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
            const Gap(10),
          ],
          const _ScoreHeader(),
          if (count == 1)
            _ScoreRow(
              name: part.name,
              label: 'Score',
              score: part.scores.first,
              onChanged: (score) => onChanged(part.withScore(0, score)),
            )
          else
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const Gap(10),
              _ScoreRow(
                name: '${part.name} ${i + 1}',
                label: '${part.name} ${i + 1}',
                score: part.scores[i],
                onChanged: (score) => onChanged(part.withScore(i, score)),
                onDelete: () => onDeleteScore(i),
              ),
            ],
        ],
      ),
    );
  }
}

const double _scoreWidth = 72;
const double _slashWidth = 22;

class _ScoreHeader extends StatelessWidget {
  const _ScoreHeader();

  @override
  Widget build(BuildContext context) {
    Widget label(String text) => SizedBox(
      width: _scoreWidth,
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: AppPalette.textSecondary(context),
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            label('Got'),
            const SizedBox(width: _slashWidth),
            label('Out of'),
          ],
        ),
      ),
    );
  }
}

class _ScoreRow extends StatefulWidget {
  const _ScoreRow({
    required this.name,
    required this.label,
    required this.score,
    required this.onChanged,
    this.onDelete,
  });

  final String name;
  final String label;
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
      width: _scoreWidth,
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
    final label = Text(
      widget.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: secondary,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    );
    final entry = [
      if (widget.onDelete case final onDelete?) ...[
        _deleteButton(widget.name, onDelete),
        const Gap(8),
      ],
      _field(_got, '${widget.name} received', isError: widget.score.isOver),
      SizedBox(
        width: _slashWidth,
        child: Text(
          '/',
          textAlign: TextAlign.center,
          style: TextStyle(color: secondary, fontWeight: FontWeight.w700),
        ),
      ),
      _field(_outOf, '${widget.name} out of'),
    ];
    return LayoutBuilder(
      builder: (context, constraints) => _isTight(context, constraints.maxWidth)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label,
                const Gap(6),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: entry),
              ],
            )
          : Row(
              children: [
                Expanded(child: label),
                ...entry,
              ],
            ),
    );
  }
}
