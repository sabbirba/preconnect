part of 'package:preconnect/pages/seat_status.dart';

extension _SeatStatusPageStateMethods on _SeatStatusPageState {
  Widget _buildPageContent(BuildContext context) {
    final hasCards = _cards.isNotEmpty;
    final listCards = _unplannedCards();
    final hasVisibleCards = listCards.isNotEmpty;
    final showRoutine =
        _selectedArchive.isEmpty &&
        PlannerController.instance.pickedSections.isNotEmpty;
    final cardCount = hasVisibleCards ? listCards.length + 1 : 1;
    final itemCount = cardCount + (showRoutine ? 1 : 0);

    final liveLabel = _service.liveSemesterLabel ?? '';
    return AppPageScaffold(
      title: 'Seat Status',
      underHeader: true,
      subtitle: _selectedArchive.isEmpty
          ? liveLabel
          : formatSemesterTitle(_selectedArchive),
      pullToRefresh: true,
      actions: [
        AppSelectDropdownChip<String>(
          title: 'Select Semester',
          icon: Icons.calendar_month_rounded,
          label: _selectedArchive.isEmpty
              ? liveLabel
              : formatSemesterTitle(_selectedArchive),
          selected: _selectedArchive.isNotEmpty,
          selectedValue: _selectedArchive,
          showBorder: false,
          options: [
            if (liveLabel.isNotEmpty)
              AppSelectOption<String>(
                value: '',
                label: liveLabel,
                icon: Icons.calendar_month_rounded,
              ),
            for (final semester in _archiveSemesters)
              if (formatSemesterTitle(semester) != liveLabel)
                AppSelectOption<String>(
                  value: semester,
                  label: formatSemesterTitle(semester),
                  icon: Icons.calendar_month_rounded,
                ),
          ],
          onSelected: (value) {
            if (mounted) _selectArchive(value);
          },
        ),
        if (_selectedArchive.isEmpty)
          HeaderActionButton(
            icon: Icons.swap_horiz_rounded,
            tooltip: 'Section Swap',
            onTap: () => LastScreen.open<void>(
              context,
              'swap',
              const SectionSwapPageLoader(),
            ),
          ),
        AppRefreshButton(
          onPressed: () => unawaited(_refreshFromButton()),
          isLoading: _isDetailsRefreshing,
        ),
      ],
      body: Stack(
        children: [
          if (_isInitialLoading && !hasCards)
            const Center(child: AppLoading())
          else
            AppRefreshList.builder(
              padding: kCardListPadding,
              onRefresh: () async {
                await Future.wait([
                  _loadArchiveSemesters(),
                  _refreshDetailsFromApi(),
                ]);
              },
              itemCount: itemCount,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFilterHeader(context),
                      if (_selectedArchive.isEmpty) ..._plannedSeatCards(),
                    ],
                  );
                }
                if (index >= cardCount) {
                  return SizedBox(
                    height:
                        _selectedArchive.isEmpty &&
                            PlannerController.instance.pickedSections.isNotEmpty
                        ? 64
                        : 0,
                  );
                }
                if (!hasCards || !hasVisibleCards) {
                  return const SizedBox.shrink();
                }
                return _seatCard(listCards[index - 1]);
              },
            ),
          if (_selectedArchive.isEmpty)
            PlannerScheduleButton(
              picked: PlannerController.instance.pickedSections,
              clashingIds: _conflictIds(),
              isRamadan: _isRamadan,
            ),
        ],
      ),
    );
  }

  List<SeatCardData> _unplannedCards() {
    if (_selectedArchive.isNotEmpty) return _visibleCards;
    return _filters.apply(
      _visibleCards,
      excludedIds: {
        for (final section in PlannerController.instance.pickedSections)
          section.sectionId,
      },
      conflictIds: _conflictIds(),
    );
  }

  Set<int> _conflictIds() =>
      _conflicts.ids(_cards, PlannerController.instance.pickedSections);

  List<Widget> _plannedSeatCards() {
    final picked = PlannerController.instance.pickedSections;
    if (picked.isEmpty) return const <Widget>[];
    final cardsById = {for (final card in _cards) card.sectionId: card};
    return [
      for (final section in picked)
        _seatCard(
          cardsById[section.sectionId] ?? SeatCardData.fromDetails(section),
        ),
    ];
  }

  Widget _seatCard(SeatCardData item) {
    return PlannerSeatCard(
      item: item,
      conflictIds: _conflictIds(),
      active: _selectedArchive.isEmpty,
      onTap: () => _showFacultyScheduleSheet(
        item.facultyInitial,
        item.faculty?.staffName,
      ),
    );
  }

  Widget _buildFilterHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [_buildSearchField(), const Gap(12), _buildFilterActions()],
      ),
    );
  }

  Widget _buildSearchField() {
    return AppSearchField(controller: _searchController, query: _filters.query);
  }

  Widget _buildFilterActions() {
    return SeatFilterBar.bound(
      filters: _filters,
      cards: _cards,
      onChanged: _setFilters,
      onReset: _resetFilters,
      plannerFilters: _selectedArchive.isEmpty,
    );
  }

  void _resetFilters() {
    _searchController.clear();
    _setFilters(SeatFilters.cleared);
  }

  void _setFilters(SeatFilters next) {
    if (next == _filters) return;
    next.save('seats.filters');
    final matchingChanged = !next.sameMatching(_filters);
    final nextVisible = matchingChanged
        ? _cards.where(next.matches).toList()
        : null;
    safeSetState(() {
      _filters = next;
      if (nextVisible != null) {
        _visibleCards
          ..clear()
          ..addAll(nextVisible);
      }
    });
  }

  void _applyCardsSnapshot(
    List<SeatCardData> nextCards, {
    bool? isInitialLoading,
  }) {
    final nextVisible = nextCards.where(_filters.matches).toList();
    if (!mounted) return;
    final cardsChanged = _areCardListsDifferent(_cards, nextCards);
    final visibleChanged = _areCardListsDifferent(_visibleCards, nextVisible);
    final loadingChanged =
        isInitialLoading != null && _isInitialLoading != isInitialLoading;
    if (!cardsChanged && !visibleChanged && !loadingChanged) {
      return;
    }
    safeSetState(() {
      _cards
        ..clear()
        ..addAll(nextCards);
      _visibleCards
        ..clear()
        ..addAll(nextVisible);
      if (isInitialLoading != null) {
        _isInitialLoading = isInitialLoading;
      }
    });
  }

  bool _areCardListsDifferent(List<SeatCardData> a, List<SeatCardData> b) {
    if (identical(a, b)) return false;
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      if (!_isSameCard(a[i], b[i])) return true;
    }
    return false;
  }

  bool _isSameCard(SeatCardData x, SeatCardData y) {
    if (x.sectionId != y.sectionId) return false;
    if (x.courseCode != y.courseCode) return false;
    if (x.sectionName != y.sectionName) return false;
    if (x.courseName != y.courseName) return false;
    if (x.facultyInitial != y.facultyInitial) return false;
    if (x.facultyMeta != y.facultyMeta) return false;
    if (x.credits != y.credits) return false;
    if (x.room != y.room) return false;
    if (x.courseType != y.courseType) return false;
    if (x.labRoom != y.labRoom) return false;
    if (x.labCourseCode != y.labCourseCode) return false;
    if (x.labName != y.labName) return false;
    if (x.labFaculties != y.labFaculties) return false;
    if (x.labSectionId != y.labSectionId) return false;
    if (x.midExamDate != y.midExamDate) return false;
    if (x.midExamStartTime != y.midExamStartTime) return false;
    if (x.midExamEndTime != y.midExamEndTime) return false;
    if (x.finalExamDate != y.finalExamDate) return false;
    if (x.finalExamStartTime != y.finalExamStartTime) return false;
    if (x.finalExamEndTime != y.finalExamEndTime) return false;
    if (x.remaining != y.remaining) return false;
    if (x.consumed != y.consumed) return false;
    if (x.total != y.total) return false;
    if (x.searchToken != y.searchToken) return false;
    if (x.lastUpdatedAt != y.lastUpdatedAt) return false;
    if (x.detailChange?.at != y.detailChange?.at) return false;
    if (x.isNew != y.isNew) return false;
    if (x.seatTrend != y.seatTrend) return false;
    if (!_sameSchedules(x.classSchedule, y.classSchedule)) return false;
    if (!_sameSchedules(x.labSchedule, y.labSchedule)) return false;
    return true;
  }

  bool _sameSchedules(
    List<SeatStatusClassSchedule> a,
    List<SeatStatusClassSchedule> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].day != b[i].day) return false;
      if (a[i].startTime != b[i].startTime) return false;
      if (a[i].endTime != b[i].endTime) return false;
    }
    return true;
  }

  void _refreshIfActive() {
    _syncSeatStream();
    if (_isLive) unawaited(_refreshDetailsFromApi());
  }

  Future<void> _refreshFromButton() async {
    final refresh = _refreshDetailsFromApi();
    safeSetState(() {});
    await refresh;
  }

  Future<void> _refreshDetailsFromApi() async {
    if (_isDetailsRefreshing) return;
    final generation = _requestGeneration;
    final archive = _selectedArchive;
    _isDetailsRefreshing = true;
    try {
      final details = archive.isEmpty
          ? await _service.fetchRealtimeSections(forceRefresh: true)
          : await _service.fetchArchiveSections(
              archive,
              onFresh: (fresh) {
                if (!mounted || generation != _requestGeneration) return;
                _applyDetailsUpdate(fresh);
              },
            );
      if (!mounted || generation != _requestGeneration) return;
      _applyDetailsUpdate(details);
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      unawaited(AppLog.write('Seat status load failed: $error'));
    } finally {
      if (mounted && generation == _requestGeneration) {
        safeSetState(() {
          _isDetailsRefreshing = false;
          _isInitialLoading = false;
        });
      }
    }
  }

  bool _isPinnedSection(int sectionId) {
    return _selectedArchive.isEmpty && SeatPins.instance.contains(sectionId);
  }

  void _showFacultyScheduleSheet(String facultyInitial, String? staffName) {
    showSeatFacultySchedule(
      context,
      cards: _cards,
      facultyInitial: facultyInitial,
      staffName: staffName,
      isRamadan: _selectedArchive.isEmpty && _isRamadan,
    );
  }
}
