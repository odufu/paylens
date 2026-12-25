import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'admin_excel_table.dart';

/// Selected date range evaluated in **Africa/Lagos (WAT, UTC+1)** time.
/// Supports optional period-over-period comparison (`compare = true`).
class AdminDateRangeSelection {
  final String presetKey;
  final String label;
  final DateTime? startDay; // Local calendar date (year, month, day) in Lagos time
  final DateTime? endDay;   // Inclusive local calendar date in Lagos time
  final bool compare;

  const AdminDateRangeSelection({
    required this.presetKey,
    required this.label,
    required this.startDay,
    required this.endDay,
    this.compare = false,
  });

  static DateTime lagosNow() => DateTime.now().toUtc().add(const Duration(hours: 1));
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Converts a raw ISO/Supabase timestamp into its Lagos calendar date (`UTC+1`).
  static DateTime? toLagosDate(dynamic raw) {
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw.toString());
    if (parsed == null) return null;
    final wat = parsed.toUtc().add(const Duration(hours: 1));
    return DateTime(wat.year, wat.month, wat.day);
  }

  bool get isAllTime => startDay == null || endDay == null;

  int get spanDays {
    if (isAllTime) return 0;
    return endDay!.difference(startDay!).inDays + 1;
  }

  DateTime? get prevStartDay {
    if (isAllTime) return null;
    return startDay!.subtract(Duration(days: spanDays));
  }

  DateTime? get prevEndDay {
    if (isAllTime) return null;
    return startDay!.subtract(const Duration(days: 1));
  }

  bool contains(dynamic rawTimestamp) {
    if (isAllTime) return true;
    final d = toLagosDate(rawTimestamp);
    if (d == null) return false;
    return !d.isBefore(startDay!) && !d.isAfter(endDay!);
  }

  bool containsInPreviousPeriod(dynamic rawTimestamp) {
    if (!compare || isAllTime) return false;
    final d = toLagosDate(rawTimestamp);
    if (d == null) return false;
    return !d.isBefore(prevStartDay!) && !d.isAfter(prevEndDay!);
  }

  String get formattedSpan {
    if (isAllTime) return 'All dates';
    final fmt = DateFormat('d MMM yyyy');
    if (startDay == endDay) return fmt.format(startDay!);
    if (startDay!.year == endDay!.year) {
      return '${DateFormat('d MMM').format(startDay!)} – ${fmt.format(endDay!)}';
    }
    return '${fmt.format(startDay!)} – ${fmt.format(endDay!)}';
  }

  String get displayLabel => isAllTime ? 'All time' : (presetKey == 'custom' ? formattedSpan : label);

  static AdminDateRangeSelection forPreset(String key, {bool compare = false}) {
    final today = dateOnly(lagosNow());
    switch (key) {
      case 'today':
        return AdminDateRangeSelection(presetKey: 'today', label: 'Today', startDay: today, endDay: today, compare: compare);
      case 'yesterday':
        final y = today.subtract(const Duration(days: 1));
        return AdminDateRangeSelection(presetKey: 'yesterday', label: 'Yesterday', startDay: y, endDay: y, compare: compare);
      case 'today_yesterday':
        return AdminDateRangeSelection(
          presetKey: 'today_yesterday',
          label: 'Today and yesterday',
          startDay: today.subtract(const Duration(days: 1)),
          endDay: today,
          compare: compare,
        );
      case 'last_7':
        return AdminDateRangeSelection(
          presetKey: 'last_7',
          label: 'Last 7 days',
          startDay: today.subtract(const Duration(days: 6)),
          endDay: today,
          compare: compare,
        );
      case 'last_14':
        return AdminDateRangeSelection(
          presetKey: 'last_14',
          label: 'Last 14 days',
          startDay: today.subtract(const Duration(days: 13)),
          endDay: today,
          compare: compare,
        );
      case 'last_28':
        return AdminDateRangeSelection(
          presetKey: 'last_28',
          label: 'Last 28 days',
          startDay: today.subtract(const Duration(days: 27)),
          endDay: today,
          compare: compare,
        );
      case 'last_30':
        return AdminDateRangeSelection(
          presetKey: 'last_30',
          label: 'Last 30 days',
          startDay: today.subtract(const Duration(days: 29)),
          endDay: today,
          compare: compare,
        );
      case 'this_week':
        final diff = today.weekday - DateTime.monday;
        return AdminDateRangeSelection(
          presetKey: 'this_week',
          label: 'This week',
          startDay: today.subtract(Duration(days: diff)),
          endDay: today,
          compare: compare,
        );
      case 'last_week':
        final thisMon = today.subtract(Duration(days: today.weekday - DateTime.monday));
        final lastMon = thisMon.subtract(const Duration(days: 7));
        final lastSun = thisMon.subtract(const Duration(days: 1));
        return AdminDateRangeSelection(
          presetKey: 'last_week',
          label: 'Last week',
          startDay: lastMon,
          endDay: lastSun,
          compare: compare,
        );
      case 'this_month':
        return AdminDateRangeSelection(
          presetKey: 'this_month',
          label: 'This month',
          startDay: DateTime(today.year, today.month, 1),
          endDay: today,
          compare: compare,
        );
      case 'last_month':
        final prevMonthEnd = DateTime(today.year, today.month, 0);
        final prevMonthStart = DateTime(prevMonthEnd.year, prevMonthEnd.month, 1);
        return AdminDateRangeSelection(
          presetKey: 'last_month',
          label: 'Last month',
          startDay: prevMonthStart,
          endDay: prevMonthEnd,
          compare: compare,
        );
      case 'last_90':
        return AdminDateRangeSelection(
          presetKey: 'last_90',
          label: 'Last 90 days',
          startDay: today.subtract(const Duration(days: 89)),
          endDay: today,
          compare: compare,
        );
      case 'this_year':
        return AdminDateRangeSelection(
          presetKey: 'this_year',
          label: 'This year',
          startDay: DateTime(today.year, 1, 1),
          endDay: today,
          compare: compare,
        );
      case 'all_time':
      default:
        return AdminDateRangeSelection(presetKey: 'all_time', label: 'All time', startDay: null, endDay: null, compare: false);
    }
  }
}

/// Session-scoped memory of recently used presets.
final List<String> _recentlyUsedPresets = ['today', 'yesterday', 'this_month'];

void _rememberPreset(String key) {
  if (key == 'custom') return;
  _recentlyUsedPresets.remove(key);
  _recentlyUsedPresets.insert(0, key);
  if (_recentlyUsedPresets.length > 3) {
    _recentlyUsedPresets.removeLast();
  }
}

const List<(String key, String label)> _allPresets = [
  ('today', 'Today'),
  ('yesterday', 'Yesterday'),
  ('today_yesterday', 'Today and yesterday'),
  ('last_7', 'Last 7 days'),
  ('last_14', 'Last 14 days'),
  ('last_28', 'Last 28 days'),
  ('last_30', 'Last 30 days'),
  ('this_week', 'This week'),
  ('last_week', 'Last week'),
  ('this_month', 'This month'),
  ('last_month', 'Last month'),
  ('last_90', 'Last 90 days'),
  ('this_year', 'This year'),
  ('all_time', 'All time'),
];

/// Compact toolbar trigger button displaying the selected Lagos-time range.
class AdminDateRangeButton extends StatelessWidget {
  final AdminDateRangeSelection selection;
  final ValueChanged<AdminDateRangeSelection> onChanged;
  final AdminTablePalette palette;

  const AdminDateRangeButton({
    super.key,
    required this.selection,
    required this.onChanged,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final active = !selection.isAllTime;
    final accent = palette.isDark ? const Color(0xFF60A5FA) : const Color(0xFF0A66C2);

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final picked = await showAdminDateRangePicker(context, initial: selection);
        if (picked != null) {
          onChanged(picked);
        }
      },
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: palette.isDark ? 0.16 : 0.08) : palette.inputFill,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? accent.withValues(alpha: 0.5) : palette.gridColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.calendarRange, size: 15, color: active ? accent : palette.mutedColor),
            const SizedBox(width: 7),
            Text(
              selection.isAllTime
                  ? 'All time'
                  : (selection.presetKey == 'custom'
                      ? selection.formattedSpan
                      : '${selection.label}: ${selection.formattedSpan}'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: active ? accent : palette.titleColor,
              ),
            ),
            if (selection.compare && !selection.isAllTime) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text('vs Prev', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: accent)),
              ),
            ],
            const SizedBox(width: 4),
            Icon(LucideIcons.chevronDown, size: 14, color: palette.mutedColor),
          ],
        ),
      ),
    );
  }
}

/// Opens the Meta/Ads-style dual-calendar Date-Range Picker dialog in Lagos Time (WAT).
Future<AdminDateRangeSelection?> showAdminDateRangePicker(
  BuildContext context, {
  required AdminDateRangeSelection initial,
}) {
  return showDialog<AdminDateRangeSelection>(
    context: context,
    builder: (_) => _AdminDateRangeDialog(initial: initial),
  );
}

class _AdminDateRangeDialog extends StatefulWidget {
  final AdminDateRangeSelection initial;
  const _AdminDateRangeDialog({required this.initial});

  @override
  State<_AdminDateRangeDialog> createState() => _AdminDateRangeDialogState();
}

class _AdminDateRangeDialogState extends State<_AdminDateRangeDialog> {
  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const List<String> _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  late String _presetKey;
  DateTime? _start;
  DateTime? _end;
  late bool _compare;
  late DateTime _leftMonth;
  late DateTime _today;
  bool _pickingEnd = false;

  @override
  void initState() {
    super.initState();
    _today = AdminDateRangeSelection.dateOnly(AdminDateRangeSelection.lagosNow());
    _presetKey = widget.initial.presetKey;
    _start = widget.initial.startDay;
    _end = widget.initial.endDay;
    _compare = widget.initial.compare;
    final anchor = _end ?? _today;
    _leftMonth = DateTime(anchor.year, anchor.month - 1, 1);
  }

  DateTime get _rightMonth => DateTime(_leftMonth.year, _leftMonth.month + 1, 1);

  void _selectPreset(String key) {
    final sel = AdminDateRangeSelection.forPreset(key, compare: _compare);
    setState(() {
      _presetKey = key;
      _start = sel.startDay;
      _end = sel.endDay;
      _pickingEnd = false;
      if (_end != null) {
        final anchor = _end!;
        _leftMonth = DateTime(anchor.year, anchor.month - 1, 1);
      }
    });
  }

  void _onTapDay(DateTime day) {
    if (day.isAfter(_today)) return;
    setState(() {
      _presetKey = 'custom';
      if (!_pickingEnd || _start == null) {
        _start = day;
        _end = day;
        _pickingEnd = true;
      } else {
        if (day.isBefore(_start!)) {
          _end = _start;
          _start = day;
        } else {
          _end = day;
        }
        _pickingEnd = false;
      }
    });
  }

  String _presetTitle(String key) {
    for (final p in _allPresets) {
      if (p.$1 == key) return p.$2;
    }
    return 'Custom';
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final isDark = p.isDark;
    final blue = isDark ? const Color(0xFF3B82F6) : const Color(0xFF0A73C0);
    final rangeBg = isDark ? const Color(0xFF1E3A5F) : const Color(0xFFCDE6F9);
    final border = p.gridColor;
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 740;

    final startText = _start != null ? DateFormat('d MMMM yyyy').format(_start!) : 'Start date';
    final endText = _end != null ? DateFormat('d MMMM yyyy').format(_end!) : 'End date';

    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: border)),
      insetPadding: EdgeInsets.symmetric(horizontal: isDesktop ? 24 : 12, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 760 : 420,
          maxHeight: isDesktop ? 510 : 650,
        ),
        child: isDesktop
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Left Presets Rail
                  SizedBox(
                    width: 196,
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(right: BorderSide(color: border)),
                      ),
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                            child: Text(
                              'Recently used',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.titleColor),
                            ),
                          ),
                          for (final rk in _recentlyUsedPresets) _presetTile(rk, blue, p),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            child: Divider(height: 1, color: border),
                          ),
                          for (final item in _allPresets) _presetTile(item.$1, blue, p),
                        ],
                      ),
                    ),
                  ),
                  // Right Dual Calendars + Footer
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _buildMonthGrid(
                                    month: _leftMonth,
                                    showPrevArrow: true,
                                    showNextArrow: false,
                                    blue: blue,
                                    rangeBg: rangeBg,
                                    p: p,
                                  ),
                                ),
                                const SizedBox(width: 22),
                                Expanded(
                                  child: _buildMonthGrid(
                                    month: _rightMonth,
                                    showPrevArrow: false,
                                    showNextArrow: true,
                                    blue: blue,
                                    rangeBg: rangeBg,
                                    p: p,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Divider(height: 1, color: border),
                        _buildFooter(context, startText, endText, blue, p, isCompact: false),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('Select Date Range (WAT)', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.titleColor)),
                        ),
                        IconButton(
                          icon: Icon(LucideIcons.x, size: 18, color: p.mutedColor),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 34,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: _allPresets.map((item) {
                        final selected = _presetKey == item.$1;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            showCheckmark: false,
                            label: Text(item.$2, style: const TextStyle(fontSize: 11)),
                            selected: selected,
                            selectedColor: blue,
                            labelStyle: TextStyle(color: selected ? Colors.white : p.titleColor, fontWeight: FontWeight.w600),
                            onSelected: (_) => _selectPreset(item.$1),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                      child: _buildMonthGrid(
                        month: DateTime(_leftMonth.year, _leftMonth.month + 1, 1),
                        showPrevArrow: true,
                        showNextArrow: true,
                        blue: blue,
                        rangeBg: rangeBg,
                        p: p,
                      ),
                    ),
                  ),
                  Divider(height: 1, color: border),
                  _buildFooter(context, startText, endText, blue, p, isCompact: true),
                ],
              ),
      ),
    );
  }

  Widget _presetTile(String key, Color blue, AdminTablePalette p) {
    final selected = _presetKey == key;
    return InkWell(
      onTap: () => _selectPreset(key),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7.5),
        child: Row(
          children: [
            Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? blue : p.mutedColor.withValues(alpha: 0.55), width: selected ? 1.8 : 1.3),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: blue),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _presetTitle(key),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: p.titleColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthGrid({
    required DateTime month,
    required bool showPrevArrow,
    required bool showNextArrow,
    required Color blue,
    required Color rangeBg,
    required AdminTablePalette p,
  }) {
    final firstDay = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leadingBlanks = firstDay.weekday % 7; // Sunday = 0
    final totalCells = leadingBlanks + daysInMonth;
    final rowCount = (totalCells / 7).ceil();

    final years = [for (int y = 2024; y <= _today.year + 1; y++) y];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Month & Year Header
        Row(
          children: [
            if (showPrevArrow)
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(LucideIcons.chevronLeft, size: 17, color: p.titleColor),
                onPressed: () => setState(() => _leftMonth = DateTime(_leftMonth.year, _leftMonth.month - 1, 1)),
              )
            else
              const SizedBox(width: 32),
            const Spacer(),
            DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: month.month,
                isDense: true,
                dropdownColor: p.surface,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.titleColor),
                items: List.generate(12, (i) => DropdownMenuItem(value: i + 1, child: Text(_months[i]))),
                onChanged: (m) {
                  if (m == null) return;
                  final delta = showPrevArrow ? 0 : 1;
                  setState(() => _leftMonth = DateTime(month.year, m - delta, 1));
                },
              ),
            ),
            const SizedBox(width: 8),
            DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: years.contains(month.year) ? month.year : _today.year,
                isDense: true,
                dropdownColor: p.surface,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.titleColor),
                items: years.map((y) => DropdownMenuItem(value: y, child: Text('$y'))).toList(),
                onChanged: (y) {
                  if (y == null) return;
                  final delta = showPrevArrow ? 0 : 1;
                  setState(() => _leftMonth = DateTime(y, month.month - delta, 1));
                },
              ),
            ),
            const Spacer(),
            if (showNextArrow)
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(LucideIcons.chevronRight, size: 17, color: p.titleColor),
                onPressed: () => setState(() => _leftMonth = DateTime(_leftMonth.year, _leftMonth.month + 1, 1)),
              )
            else
              const SizedBox(width: 32),
          ],
        ),
        const SizedBox(height: 8),
        // Weekday labels
        Row(
          children: _weekdays
              .map((w) => Expanded(
                    child: Center(
                      child: Text(w, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.mutedColor)),
                    ),
                  ))
              .toList(),
        ),
        const SizedBox(height: 6),
        // Calendar weeks
        for (int row = 0; row < rowCount; row++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: List.generate(7, (col) {
                final cellIdx = row * 7 + col;
                final dayNum = cellIdx - leadingBlanks + 1;
                if (dayNum < 1 || dayNum > daysInMonth) {
                  return const Expanded(child: SizedBox(height: 31));
                }
                final d = DateTime(month.year, month.month, dayNum);
                final isFuture = d.isAfter(_today);
                final isStart = _start != null && d == _start;
                final isEnd = _end != null && d == _end;
                final inRange = _start != null && _end != null && d.isAfter(_start!) && d.isBefore(_end!);
                final isToday = d == _today;

                return Expanded(
                  child: GestureDetector(
                    onTap: isFuture ? null : () => _onTapDay(d),
                    child: Container(
                      height: 31,
                      decoration: BoxDecoration(
                        color: inRange
                            ? rangeBg
                            : ((isStart && _end != null && _start != _end) || (isEnd && _start != null && _start != _end)
                                ? rangeBg
                                : Colors.transparent),
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(isStart || col == 0 ? 6 : 0),
                          right: Radius.circular(isEnd || col == 6 ? 6 : 0),
                        ),
                      ),
                      child: Center(
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: (isStart || isEnd) ? blue : Colors.transparent,
                            borderRadius: BorderRadius.circular(6),
                            border: isToday && !isStart && !isEnd
                                ? Border.all(color: blue.withValues(alpha: 0.7))
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              '$dayNum',
                              style: TextStyle(
                                fontSize: 12.2,
                                fontWeight: (isStart || isEnd || isToday) ? FontWeight.w800 : FontWeight.w500,
                                color: (isStart || isEnd)
                                    ? Colors.white
                                    : (isFuture ? p.mutedColor.withValues(alpha: 0.4) : p.titleColor),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
      ],
    );
  }

  Widget _buildFooter(
    BuildContext context,
    String startText,
    String endText,
    Color blue,
    AdminTablePalette p, {
    required bool isCompact,
  }) {
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Checkbox(
              value: _compare,
              activeColor: blue,
              visualDensity: VisualDensity.compact,
              onChanged: _start == null ? null : (v) => setState(() => _compare = v ?? false),
            ),
            Text('Compare', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.titleColor)),
            if (_compare && _start != null && _end != null) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'vs previous ${(_end!.difference(_start!).inDays + 1)} day(s)',
                  style: TextStyle(fontSize: 11, color: p.mutedColor),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: p.inputFill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.gridColor),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _allPresets.any((a) => a.$1 == _presetKey) ? _presetKey : 'custom',
                  isDense: true,
                  dropdownColor: p.surface,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.titleColor),
                  items: [
                    ..._allPresets.map((e) => DropdownMenuItem(value: e.$1, child: Text(e.$2))),
                    const DropdownMenuItem(value: 'custom', child: Text('Custom range')),
                  ],
                  onChanged: (v) {
                    if (v != null && v != 'custom') _selectPreset(v);
                  },
                ),
              ),
            ),
            _dateBox(startText, p),
            Text('–', style: TextStyle(color: p.mutedColor, fontWeight: FontWeight.bold)),
            _dateBox(endText, p),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                'Dates are shown in Lagos Time (WAT)',
                style: TextStyle(fontSize: 10.5, color: p.mutedColor),
              ),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: p.gridColor),
                minimumSize: const Size(0, 36),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: Text('Cancel', style: TextStyle(fontSize: 12.5, color: p.titleColor)),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: () {
                _rememberPreset(_presetKey);
                final result = AdminDateRangeSelection(
                  presetKey: _presetKey,
                  label: _presetKey == 'custom' ? 'Custom' : _presetTitle(_presetKey),
                  startDay: _start,
                  endDay: _end,
                  compare: _start != null && _compare,
                );
                Navigator.pop(context, result);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: isCompact ? AppColors.primaryForest : blue,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 36),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Update', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(isCompact ? 12 : 16, 8, isCompact ? 12 : 16, 12),
      child: controls,
    );
  }

  Widget _dateBox(String text, AdminTablePalette p) {
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.inputFill,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.gridColor),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.titleColor)),
    );
  }
}
