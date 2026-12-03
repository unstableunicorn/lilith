// The History tab: the temperature trend, then cycles, days and readings.

import 'package:lilith/content/perimenopause.dart';
import 'package:lilith/content/symptom_advice.dart' show Source;
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/page_settings_repository.dart';
import 'package:lilith/domain/cycle_statistics.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/perimenopause.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/temperature_reading.dart';
import 'package:lilith/ui/components/components.dart';
import 'package:lilith/ui/core/dates.dart';
import 'package:lilith/ui/core/url_opener.dart';
import 'package:lilith/ui/history/history_view_model.dart';
import 'package:lilith/ui/period/period_form_screen.dart';
import 'package:lilith/ui/period/period_form_view_model.dart';
import 'package:lilith/ui/shell/shell_tabs.dart';
import 'package:lilith/ui/theme/lilith_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

abstract final class HistoryKeys {
  static const Key loading = Key('history.loading');
  static const Key error = Key('history.error');
  static const Key dismissError = Key('history.dismissError');
  static const Key empty = Key('history.empty');
  static const Key nightChart = Key('history.nightChart');
  static const Key calendar = Key('history.calendar');
  static const Key calendarPrev = Key('history.calendarPrev');
  static const Key calendarNext = Key('history.calendarNext');
  static Key calendarDay(DateTime d) => Key('history.calendarDay.$d');
  static const Key confirm = Key('history.confirm');
  static const Key cancel = Key('history.cancel');
  static Key cycle(DateTime d) => Key('history.cycle.$d');
  static Key removeCycle(DateTime d) => Key('history.removeCycle.$d');
  static Key editCycle(DateTime d) => Key('history.editCycle.$d');
  static const Key addPeriod = Key('history.addPeriod');
  static const Key addReading = Key('history.addReading');
  static const Key addReadingDay = Key('history.addReadingDay');
  static const Key addReadingValue = Key('history.addReadingValue');
  static const Key addReadingSave = Key('history.addReadingSave');
  static const Key addReadingProblem = Key('history.addReadingProblem');
  static Key day(DateTime d) => Key('history.day.$d');
  static Key dayNote(DateTime d) => Key('history.dayNote.$d');
  static Key daySummary(DateTime d) => Key('history.daySummary.$d');
  static Key dayDose(DateTime d) => Key('history.dayDose.$d');
  static const Key filterDose = Key('history.filterDose');
  static Key reading(DateTime d) => Key('history.reading.$d');
  static Key removeReading(DateTime d) => Key('history.removeReading.$d');
  static const Key expandAll = Key('history.expandAll');
  static const Key search = Key('history.search');
  static const Key filters = Key('history.filters');
  static const Key filterBleeding = Key('history.filterBleeding');
  static Key filterPain(int level) => Key('history.filterPain.$level');
  static Key filterSymptom(Symptom s) => Key('history.filterSymptom.${s.name}');
  static const Key clearFilters = Key('history.clearFilters');
  static const Key matchCount = Key('history.matchCount');
  static const Key noMatches = Key('history.noMatches');
  static const Key statistics = Key('history.statistics');
  static Key statisticFlag(StatisticFlag f) =>
      Key('history.statisticFlag.${f.name}');
  static const Key statisticsSource = Key('history.statisticsSource');
  static const Key irregular = Key('history.irregular');
  static const Key irregularSource = Key('history.irregularSource');
  static const Key stage = Key('history.stage');
  static const Key stageSource = Key('history.stageSource');
}

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({this.now = DateTime.now, super.key});

  /// The clock, injected so tests pick the day.
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (context) =>
        HistoryViewModel(context.read<HealthRepository>(), now: now),
    child: const _HistoryView(),
  );
}

class _HistoryView extends StatelessWidget {
  const _HistoryView();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HistoryViewModel>();
    final shows = context.watch<PageSettingsRepository>().settings;
    final today = vm.today;
    String date(DateTime d) => formatShortDate(d, today: today);
    return PageScaffold(
      title: 'History',
      actions: const [AppMenu()],
      children: [
        if (vm.error case final error?)
          NoticeBanner(
            key: HistoryKeys.error,
            message: _describe(error),
            dismissKey: HistoryKeys.dismissError,
            onDismiss: vm.clearError,
          ),
        Wrap(
          spacing: Space.sm,
          children: [
            TextButton.icon(
              key: HistoryKeys.addPeriod,
              onPressed: () => _openForm(context, PeriodFormMode.pastPeriod),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add a past period'),
            ),
            TextButton.icon(
              key: HistoryKeys.addReading,
              onPressed: () => _addReading(context, vm),
              icon: const Icon(Icons.thermostat_rounded),
              label: const Text('Add a reading'),
            ),
          ],
        ),
        if (!vm.isLoaded)
          const BusyIndicator(
            key: HistoryKeys.loading,
            label: 'Loading your data',
          )
        else if (!vm.hasHistory)
          const AppCard(
            key: HistoryKeys.empty,
            icon: Icons.insights_rounded,
            title: 'Nothing here yet',
            child: Text(
              'Your periods, days and temperatures will be listed here as '
              'you log them.',
            ),
          )
        else ...[
          if (shows.showCalendar)
            AppCard(
              key: HistoryKeys.calendar,
              icon: Icons.calendar_month_rounded,
              title: 'Calendar',
              child: MonthCalendar(
                title: formatMonth(vm.month),
                days: vm.calendarDaysFor(shows.fertileWindowMode),
                leadingBlanks: vm.calendarLeadingBlanks,
                today: today,
                onPrevious: vm.previousMonth,
                onNext: vm.nextMonth,
                onDay: (day) => context.read<ShellTabs>().openLog(day),
                dayKey: HistoryKeys.calendarDay,
                previousKey: HistoryKeys.calendarPrev,
                nextKey: HistoryKeys.calendarNext,
              ),
            ),
          if (shows.showTemperatureChart && vm.chartReadings.isNotEmpty)
            AppCard(
              icon: Icons.thermostat_rounded,
              title: 'Temperature trend',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your last ${vm.chartReadings.length} readings, with '
                    'your periods and the days after ovulation shaded.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  TemperatureChart(
                    readings: vm.chartReadings,
                    periodStarts: vm.periodStarts,
                    periods: vm.periodSpans,
                    luteal: vm.lutealSpan,
                  ),
                ],
              ),
            ),
          if (vm.chartNights.isNotEmpty)
            AppCard(
              key: HistoryKeys.nightChart,
              icon: Icons.watch_rounded,
              title: 'Change from your baseline',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your last ${vm.chartNights.length} nights from your '
                    'wearable, above or below your average over them.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  TrendChart(
                    points: [
                      for (final n in vm.nightsFromAverage)
                        ChartPoint(date: n.date, value: n.celsius),
                    ],
                    unit: '°C',
                    menstrual: vm.periodSpans,
                    luteal: vm.lutealSpan,
                    starts: vm.periodStarts,
                    zeroLine: true,
                    subject: 'change from baseline',
                  ),
                ],
              ),
            ),
          if (vm.statistics case final s?) _StatisticsCard(vm: vm, stats: s),
          if (vm.irregularity case final i?)
            _IrregularCard(vm: vm, irregularity: i),
          const SectionHeading('Your days'),
          _SearchAndFilters(vm: vm),
          if (vm.isFiltering && vm.matchCount == 0)
            const Padding(
              key: HistoryKeys.noMatches,
              padding: EdgeInsets.symmetric(vertical: Space.md),
              child: Text('No days match. Try fewer filters.'),
            ),
          for (final c in vm.cycles)
            _CycleTile(
              key: ValueKey('${c.start}.${vm.expansionVersion}'),
              cycle: c,
              date: date,
              expanded: vm.isExpanded(c.start),
              onExpansionChanged: (open) =>
                  vm.setExpanded(c.start, expanded: open),
              onEdit: () => _openForm(
                context,
                PeriodFormMode.edit,
                editing: vm.periodStarting(c.start),
              ),
              onRemove: () => _confirm(
                context,
                'Remove the period start on ${date(c.start)}?',
                () => vm.removePeriod(c.start),
              ),
              onRemoveReading: (r) => _confirm(
                context,
                'Remove the reading from ${date(r.date)}?',
                () => vm.removeReading(r.date),
              ),
            ),
          if (vm.daysBeforeFirstPeriod.isNotEmpty ||
              vm.readingsBeforeFirstPeriod.isNotEmpty) ...[
            SectionHeading(
              vm.hasCycles ? 'Before your first period' : 'Logged so far',
            ),
            for (final log in vm.daysBeforeFirstPeriod) _DayTile(log: log),
            for (final r in vm.readingsBeforeFirstPeriod)
              _ReadingTile(
                reading: r,
                onRemove: () => _confirm(
                  context,
                  'Remove the reading from ${date(r.date)}?',
                  () => vm.removeReading(r.date),
                ),
              ),
          ],
        ],
      ],
    );
  }

  void _openForm(
    BuildContext context,
    PeriodFormMode mode, {
    PeriodEvent? editing,
  }) {
    final repo = context.read<HealthRepository>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider.value(
          value: repo,
          child: PeriodFormScreen(mode: mode, editing: editing),
        ),
      ),
    );
  }

  Future<void> _addReading(BuildContext context, HistoryViewModel vm) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _AddReadingDialog(vm: vm),
    );
  }

  Future<void> _confirm(
    BuildContext context,
    String question,
    Future<void> Function() onConfirm,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            key: HistoryKeys.cancel,
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: HistoryKeys.confirm,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (yes ?? false) await onConfirm();
  }

  String _describe(RepositoryError error) => switch (error) {
    RepositoryError.saveFailed =>
      'Your change is kept here but could not be saved to your pod.',
    RepositoryError.notLoggedIn => 'Your session has ended. Log in again.',
    _ => 'Your data could not be read from your pod.',
  };
}

/// A day and a temperature, checked before they are kept.
class _AddReadingDialog extends StatefulWidget {
  const _AddReadingDialog({required this.vm});

  final HistoryViewModel vm;

  @override
  State<_AddReadingDialog> createState() => _AddReadingDialogState();
}

class _AddReadingDialogState extends State<_AddReadingDialog> {
  late DateTime _day = widget.vm.today;
  final _value = TextEditingController();
  bool _refused = false;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add a reading'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          key: HistoryKeys.addReadingDay,
          onPressed: _pickDay,
          icon: const Icon(Icons.event_rounded),
          label: Text(formatDay(_day)),
        ),
        TextField(
          key: HistoryKeys.addReadingValue,
          controller: _value,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Temperature (°C)',
            hintText: '36.4',
          ),
          onSubmitted: (_) => _save(),
        ),
        if (_refused)
          const ProblemText(
            key: HistoryKeys.addReadingProblem,
            'Enter a body temperature between '
            '${TemperatureReading.minCelsius} and '
            '${TemperatureReading.maxCelsius} °C.',
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: HistoryKeys.addReadingSave,
        onPressed: _save,
        child: const Text('Save'),
      ),
    ],
  );

  Future<void> _pickDay() async {
    final today = widget.vm.today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(today.year - 3, today.month, today.day),
      lastDate: today,
    );
    if (picked != null) setState(() => _day = picked);
  }

  Future<void> _save() async {
    final celsius = double.tryParse(_value.text.replaceAll(',', '.'));
    final saved = celsius != null && await widget.vm.addReading(_day, celsius);
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop();
    } else {
      setState(() => _refused = true);
    }
  }
}

/// The search box and filters over the days, with the match count or, when
/// not filtering, expand and collapse all.
class _SearchAndFilters extends StatefulWidget {
  const _SearchAndFilters({required this.vm});

  final HistoryViewModel vm;

  @override
  State<_SearchAndFilters> createState() => _SearchAndFiltersState();
}

class _SearchAndFiltersState extends State<_SearchAndFilters> {
  late final _search = TextEditingController(text: widget.vm.query);
  bool _showFilters = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    _search.clear();
    widget.vm.clearFilters();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final matches = vm.matchCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: HistoryKeys.search,
                controller: _search,
                onChanged: vm.setQuery,
                decoration: const InputDecoration(
                  labelText: 'Search your days',
                  hintText: 'cramps, heavy flow, headache',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ),
            IconButton(
              key: HistoryKeys.filters,
              tooltip: _showFilters ? 'Hide filters' : 'Show filters',
              isSelected: _showFilters,
              icon: const Icon(Icons.filter_list_rounded),
              onPressed: () => setState(() => _showFilters = !_showFilters),
            ),
          ],
        ),
        if (_showFilters) ...[
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              FilterChip(
                key: HistoryKeys.filterBleeding,
                label: const Text('Bleeding days'),
                selected: vm.bleedingOnly,
                onSelected: (on) => vm.setBleedingOnly(on: on),
              ),
              for (final level in HistoryViewModel.painThresholds)
                ChoiceChip(
                  key: HistoryKeys.filterPain(level),
                  label: Text('Pain $level+'),
                  selected: vm.minPain == level,
                  onSelected: (on) => vm.setMinPain(on ? level : null),
                ),
              for (final s in Symptom.values)
                FilterChip(
                  key: HistoryKeys.filterSymptom(s),
                  label: Text(s.label),
                  selected: vm.symptomFilter.contains(s),
                  onSelected: (_) => vm.toggleSymptomFilter(s),
                ),
              if (vm.tracksDoses)
                FilterChip(
                  key: HistoryKeys.filterDose,
                  label: const Text('Missed or late dose'),
                  selected: vm.doseProblemsOnly,
                  onSelected: (on) => vm.setDoseProblemsOnly(on: on),
                ),
            ],
          ),
        ],
        const SizedBox(height: Space.sm),
        if (vm.isFiltering)
          Row(
            children: [
              Expanded(
                child: Text(
                  key: HistoryKeys.matchCount,
                  '$matches ${matches == 1 ? 'day matches' : 'days match'}',
                ),
              ),
              TextButton.icon(
                key: HistoryKeys.clearFilters,
                onPressed: _clear,
                icon: const Icon(Icons.clear_rounded),
                label: const Text('Clear'),
              ),
            ],
          )
        else if (vm.hasCycles)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: HistoryKeys.expandAll,
              onPressed: vm.allExpanded ? vm.collapseAll : vm.expandAll,
              icon: Icon(
                vm.allExpanded
                    ? Icons.unfold_less_rounded
                    : Icons.unfold_more_rounded,
              ),
              label: Text(vm.allExpanded ? 'Collapse all' : 'Expand all'),
            ),
          ),
      ],
    );
  }
}

/// Cycle and period length ranges over every cycle, and any flags with
/// their source.
class _StatisticsCard extends StatelessWidget {
  const _StatisticsCard({required this.vm, required this.stats});

  final HistoryViewModel vm;
  final CycleStatistics stats;

  @override
  Widget build(BuildContext context) {
    final flags = stats.flags;
    final periods = vm.periodRangeText(stats);
    return AppCard(
      key: HistoryKeys.statistics,
      icon: Icons.insights_rounded,
      title: 'Your cycles in numbers',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.sm,
        children: [
          Text('Cycle length: ${vm.cycleRangeText(stats)}'),
          if (periods != null) Text('Period length: $periods'),
          for (final f in StatisticFlag.values)
            if (flags.contains(f))
              Text(key: HistoryKeys.statisticFlag(f), vm.flagText(stats, f)),
          if (flags.isNotEmpty)
            ActionChip(
              key: HistoryKeys.statisticsSource,
              avatar: const Icon(Icons.open_in_new_rounded),
              label: Text(statisticsSource.name),
              onPressed: () =>
                  context.read<UrlOpener>()(Uri.parse(statisticsSource.url)),
            ),
        ],
      ),
    );
  }
}

/// Why the cycles count as irregular, worth raising with a doctor, and with
/// the Perimenopause chip the stage they fit; each with its source.
class _IrregularCard extends StatelessWidget {
  const _IrregularCard({required this.vm, required this.irregularity});

  final HistoryViewModel vm;
  final CycleIrregularity irregularity;

  @override
  Widget build(BuildContext context) {
    final openUrl = context.read<UrlOpener>();
    final stage = vm.stageText(irregularity);
    ActionChip source(Key key, Source s) => ActionChip(
      key: key,
      avatar: const Icon(Icons.open_in_new_rounded),
      label: Text(s.name),
      onPressed: () => openUrl(Uri.parse(s.url)),
    );
    return AppCard(
      key: HistoryKeys.irregular,
      icon: Icons.timeline_rounded,
      title: 'Irregular cycles',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.sm,
        children: [
          Text(vm.irregularText(irregularity)),
          if (stage != null) Text(key: HistoryKeys.stage, stage),
          Wrap(
            spacing: Space.sm,
            children: [
              source(HistoryKeys.irregularSource, statisticsSource),
              if (stage != null) source(HistoryKeys.stageSource, strawSource),
            ],
          ),
        ],
      ),
    );
  }
}

/// One cycle, open as [expanded] says: its period, then the days and
/// readings in it.
class _CycleTile extends StatelessWidget {
  const _CycleTile({
    required this.cycle,
    required this.date,
    required this.expanded,
    required this.onExpansionChanged,
    required this.onEdit,
    required this.onRemove,
    required this.onRemoveReading,
    super.key,
  });

  final CycleEntry cycle;
  final String Function(DateTime) date;
  final bool expanded;
  final ValueChanged<bool> onExpansionChanged;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final void Function(TemperatureReading) onRemoveReading;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: HistoryKeys.cycle(cycle.start),
    initiallyExpanded: expanded,
    onExpansionChanged: onExpansionChanged,
    leading: const Icon(Icons.water_drop_rounded),
    title: Text('Started ${date(cycle.start)}'),
    subtitle: Text(HistoryViewModel.cycleText(cycle)),
    children: [
      Wrap(
        spacing: Space.sm,
        children: [
          TextButton.icon(
            key: HistoryKeys.editCycle(cycle.start),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_rounded),
            label: const Text('Edit period'),
          ),
          TextButton.icon(
            key: HistoryKeys.removeCycle(cycle.start),
            onPressed: onRemove,
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Remove period'),
          ),
        ],
      ),
      for (final log in cycle.days) _DayTile(log: log),
      for (final r in cycle.readings)
        _ReadingTile(reading: r, onRemove: () => onRemoveReading(r)),
      if (cycle.days.isEmpty && cycle.readings.isEmpty)
        const ListTile(
          dense: true,
          title: Text('Nothing else logged in this cycle.'),
        ),
    ],
  );
}

class _DayTile extends StatelessWidget {
  const _DayTile({required this.log});

  final DailyLog log;

  @override
  Widget build(BuildContext context) {
    final vm = context.read<HistoryViewModel>();
    return ListTile(
      key: HistoryKeys.day(log.date),
      leading: const Icon(Icons.edit_note_rounded),
      title: Text(formatDay(log.date)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (vm.summaryLine(log) case final summary?)
            Text(key: HistoryKeys.daySummary(log.date), summary),
          if (vm.doseText(log.date) case final dose?)
            Text(key: HistoryKeys.dayDose(log.date), dose),
          if (log.note case final note?)
            Text(
              key: HistoryKeys.dayNote(log.date),
              note,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => context.read<ShellTabs>().openLog(log.date),
    );
  }
}

class _ReadingTile extends StatelessWidget {
  const _ReadingTile({required this.reading, required this.onRemove});

  final TemperatureReading reading;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => ListTile(
    key: HistoryKeys.reading(reading.date),
    leading: const Icon(Icons.thermostat_rounded),
    title: Text('${reading.celsius} °C'),
    subtitle: Text(formatDay(reading.date)),
    trailing: IconButton(
      key: HistoryKeys.removeReading(reading.date),
      tooltip: 'Remove this reading',
      icon: const Icon(Icons.delete_outline_rounded),
      onPressed: onRemove,
    ),
  );
}
