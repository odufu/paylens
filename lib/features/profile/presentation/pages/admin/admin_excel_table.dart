import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';

/// Column definition for [AdminExcelTable].
class AdminExcelColumn<T> {
  final String key;
  final String label;
  final double defaultWidth;
  final double minWidth;
  final TextAlign align;
  final int Function(T a, T b)? comparator;
  final Widget Function(BuildContext context, T row, int rowIndex, AdminTablePalette p) cellBuilder;

  const AdminExcelColumn({
    required this.key,
    required this.label,
    required this.defaultWidth,
    this.minWidth = 72,
    this.align = TextAlign.left,
    this.comparator,
    required this.cellBuilder,
  });
}

/// Shared neutral dark / clean light palette tokens for all Admin Excel tables.
class AdminTablePalette {
  final bool isDark;
  final Color bg;
  final Color surface;
  final Color headerBg;
  final Color zebraBg;
  final Color hoverBg;
  final Color gridColor;
  final Color titleColor;
  final Color mutedColor;
  final Color emerald;
  final Color amberMuted;
  final Color redMuted;
  final Color inputFill;
  final Color purpleMuted;
  final Color blueMuted;

  const AdminTablePalette._({
    required this.isDark,
    required this.bg,
    required this.surface,
    required this.headerBg,
    required this.zebraBg,
    required this.hoverBg,
    required this.gridColor,
    required this.titleColor,
    required this.mutedColor,
    required this.emerald,
    required this.amberMuted,
    required this.redMuted,
    required this.inputFill,
    required this.purpleMuted,
    required this.blueMuted,
  });

  factory AdminTablePalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const AdminTablePalette._(
        isDark: true,
        bg: Color(0xFF0F1115),
        surface: Color(0xFF161920),
        headerBg: Color(0xFF1C2029),
        zebraBg: Color(0xFF191D26),
        hoverBg: Color(0xFF222733),
        gridColor: Color(0xFF262B36),
        titleColor: Color(0xFFE6EAF0),
        mutedColor: Color(0xFF949DAA),
        emerald: Color(0xFF34D399),
        amberMuted: Color(0xFFD1A054),
        redMuted: Color(0xFFF87171),
        inputFill: Color(0xFF12151B),
        purpleMuted: Color(0xFFA78BFA),
        blueMuted: Color(0xFF60A5FA),
      );
    }
    return const AdminTablePalette._(
      isDark: false,
      bg: Color(0xFFF6F8F7),
      surface: Colors.white,
      headerBg: Color(0xFFF1F5F9),
      zebraBg: Color(0xFFFAFAFC),
      hoverBg: Color(0xFFEEF2F6),
      gridColor: Color(0xFFE5E7EB),
      titleColor: AppColors.textDark,
      mutedColor: AppColors.textGrey,
      emerald: AppColors.successGreen,
      amberMuted: Color(0xFFB45309),
      redMuted: AppColors.errorRed,
      inputFill: Colors.white,
      purpleMuted: Colors.purple,
      blueMuted: Color(0xFF1D4ED8),
    );
  }
}

/// Reusable Excel-style full-space data grid with:
/// - Drag-to-resize column borders (+ double-click edge to reset)
/// - Clickable sortable headers (asc/desc)
/// - Bidirectional scrollbars + full-viewport filler width
/// - Zebra striping, hover highlights, virtualized rows, and tap-to-inspect modal callback
class AdminExcelTable<T> extends StatefulWidget {
  final List<AdminExcelColumn<T>> columns;
  final List<T> rows;
  final bool isLoading;
  final String loadingText;
  final String emptyText;
  final String footerSummary;
  final String footerHint;
  final String? initialSortKey;
  final bool initialSortAsc;
  final void Function(T row)? onRowTap;
  final double rowHeight;
  final int initialPageSize;
  final List<int> pageSizeOptions;

  const AdminExcelTable({
    super.key,
    required this.columns,
    required this.rows,
    this.isLoading = false,
    this.loadingText = 'Loading records...',
    this.emptyText = 'No records match the selected filters.',
    this.footerSummary = '',
    this.footerHint = 'Tap any row to view/edit • Drag column edges to resize',
    this.initialSortKey,
    this.initialSortAsc = true,
    this.onRowTap,
    this.rowHeight = 44,
    this.initialPageSize = 25,
    this.pageSizeOptions = const [15, 25, 50, 100],
  });

  @override
  State<AdminExcelTable<T>> createState() => _AdminExcelTableState<T>();
}

class _AdminExcelTableState<T> extends State<AdminExcelTable<T>> {
  final ScrollController _hScrollController = ScrollController();
  final ScrollController _vScrollController = ScrollController();

  late List<double> _colWidths;
  late List<T> _cachedSorted;
  late int _pageSize;
  int _pageIndex = 0;

  int? _hoveredResizeIndex;
  int? _draggingResizeIndex;
  int? _hoveredRowIndex;
  String? _sortKey;
  bool _sortAsc = true;

  @override
  void initState() {
    super.initState();
    _colWidths = widget.columns.map((c) => c.defaultWidth).toList();
    _sortKey = widget.initialSortKey;
    _sortAsc = widget.initialSortAsc;
    _pageSize = widget.initialPageSize;
    _cachedSorted = _computeSorted();
  }

  @override
  void didUpdateWidget(covariant AdminExcelTable<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.columns.length != widget.columns.length) {
      _colWidths = widget.columns.map((c) => c.defaultWidth).toList();
    }
    if (!identical(oldWidget.rows, widget.rows) ||
        oldWidget.rows.length != widget.rows.length) {
      _cachedSorted = _computeSorted();
      final totalPages = _totalPagesFor(_cachedSorted.length);
      if (_pageIndex >= totalPages) {
        _pageIndex = math.max(0, totalPages - 1);
      }
      _hoveredRowIndex = null;
    }
  }

  @override
  void dispose() {
    _hScrollController.dispose();
    _vScrollController.dispose();
    super.dispose();
  }

  int _totalPagesFor(int totalRows) {
    if (totalRows <= 0) return 1;
    return (totalRows + _pageSize - 1) ~/ _pageSize;
  }

  bool get _hasResizedColumns {
    for (int i = 0; i < widget.columns.length; i++) {
      if ((_colWidths[i] - widget.columns[i].defaultWidth).abs() > 0.5) {
        return true;
      }
    }
    return false;
  }

  List<T> _computeSorted() {
    final copy = List<T>.from(widget.rows);
    if (_sortKey == null) return copy;
    final col = widget.columns.where((c) => c.key == _sortKey).firstOrNull;
    if (col?.comparator == null) return copy;
    copy.sort((a, b) {
      final cmp = col!.comparator!(a, b);
      return _sortAsc ? cmp : -cmp;
    });
    return copy;
  }

  void _onSort(String key) {
    setState(() {
      if (_sortKey == key) {
        _sortAsc = !_sortAsc;
      } else {
        _sortKey = key;
        _sortAsc = true;
      }
      _pageIndex = 0;
      _cachedSorted = _computeSorted();
    });
    if (_vScrollController.hasClients) {
      _vScrollController.jumpTo(0);
    }
  }

  void _goToPage(int targetPage, int totalPages) {
    final clamped = targetPage.clamp(0, totalPages - 1);
    if (clamped == _pageIndex) return;
    setState(() {
      _pageIndex = clamped;
      _hoveredRowIndex = null;
    });
    if (_vScrollController.hasClients) {
      _vScrollController.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final totalRows = _cachedSorted.length;
    final totalPages = _totalPagesFor(totalRows);
    final safePage = _pageIndex.clamp(0, totalPages - 1);
    final startIdx = totalRows == 0 ? 0 : safePage * _pageSize;
    final endIdx = math.min(startIdx + _pageSize, totalRows);
    final List<T> pageRows =
        totalRows == 0 ? <T>[] : _cachedSorted.sublist(startIdx, endIdx);

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.gridColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final baseTotal = _colWidths.fold<double>(0.0, (a, b) => a + b);
                final tableWidth = math.max(baseTotal, constraints.maxWidth);
                final fillerWidth = math.max(0.0, tableWidth - baseTotal);

                return Scrollbar(
                  controller: _hScrollController,
                  thumbVisibility: true,
                  notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                    controller: _hScrollController,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: tableWidth,
                      height: constraints.maxHeight,
                      child: Column(
                        children: [
                          // Sticky Header Row
                          Container(
                            height: 42,
                            decoration: BoxDecoration(
                              color: p.headerBg,
                              border: Border(
                                bottom: BorderSide(color: p.gridColor, width: 1.2),
                              ),
                            ),
                            child: Row(
                              children: [
                                for (int i = 0; i < widget.columns.length; i++)
                                  _buildHeaderCell(i, widget.columns[i], _colWidths[i], p),
                                if (fillerWidth > 0) SizedBox(width: fillerWidth),
                              ],
                            ),
                          ),

                          // Virtualized Paginated Body
                          Expanded(
                            child: widget.isLoading && pageRows.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const CircularProgressIndicator(
                                          color: AppColors.primaryForest,
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          widget.loadingText,
                                          style: TextStyle(fontSize: 13, color: p.mutedColor),
                                        ),
                                      ],
                                    ),
                                  )
                                : pageRows.isEmpty
                                    ? Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(24),
                                          child: Text(
                                            widget.emptyText,
                                            style: TextStyle(fontSize: 13, color: p.mutedColor),
                                          ),
                                        ),
                                      )
                                    : Scrollbar(
                                        controller: _vScrollController,
                                        thumbVisibility: true,
                                        child: ListView.builder(
                                          controller: _vScrollController,
                                          itemCount: pageRows.length,
                                          itemExtent: widget.rowHeight,
                                          itemBuilder: (context, localIdx) {
                                            final row = pageRows[localIdx];
                                            final globalIdx = startIdx + localIdx;
                                            final isHovered = _hoveredRowIndex == localIdx;
                                            final rowBg = isHovered
                                                ? p.hoverBg
                                                : (localIdx.isOdd ? p.zebraBg : p.surface);

                                            return RepaintBoundary(
                                              child: MouseRegion(
                                                cursor: widget.onRowTap != null
                                                    ? SystemMouseCursors.click
                                                    : SystemMouseCursors.basic,
                                                onEnter: (_) {
                                                  if (_hoveredRowIndex != localIdx) {
                                                    setState(() => _hoveredRowIndex = localIdx);
                                                  }
                                                },
                                                onExit: (_) {
                                                  if (_hoveredRowIndex == localIdx) {
                                                    setState(() => _hoveredRowIndex = null);
                                                  }
                                                },
                                                child: GestureDetector(
                                                  behavior: HitTestBehavior.opaque,
                                                  onTap: widget.onRowTap != null
                                                      ? () => widget.onRowTap!(row)
                                                      : null,
                                                  child: Container(
                                                    height: widget.rowHeight,
                                                    decoration: BoxDecoration(
                                                      color: rowBg,
                                                      border: Border(
                                                        bottom: BorderSide(color: p.gridColor),
                                                      ),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        for (int c = 0; c < widget.columns.length; c++)
                                                          Container(
                                                            width: _colWidths[c],
                                                            height: widget.rowHeight,
                                                            padding: const EdgeInsets.symmetric(
                                                                horizontal: 10),
                                                            decoration: BoxDecoration(
                                                              border: Border(
                                                                right: BorderSide(color: p.gridColor),
                                                              ),
                                                            ),
                                                            alignment: _align(widget.columns[c].align),
                                                            child: widget.columns[c].cellBuilder(
                                                              context,
                                                              row,
                                                              globalIdx,
                                                              p,
                                                            ),
                                                          ),
                                                        if (fillerWidth > 0)
                                                          SizedBox(width: fillerWidth),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Compact Status & Pagination Footer Bar
          Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: p.headerBg,
              border: Border(top: BorderSide(color: p.gridColor)),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  totalRows == 0
                      ? '0 rows'
                      : 'Showing ${startIdx + 1}–$endIdx of $totalRows${widget.footerSummary.isNotEmpty ? '  •  ${widget.footerSummary}' : ''}',
                  style: TextStyle(fontSize: 11.5, color: p.mutedColor),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_hasResizedColumns) ...[
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _colWidths = widget.columns.map((c) => c.defaultWidth).toList();
                          });
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                          minimumSize: const Size(0, 26),
                        ),
                        child: Text(
                          'Reset widths',
                          style: TextStyle(fontSize: 11.5, color: p.titleColor),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Text('Rows:', style: TextStyle(fontSize: 11.5, color: p.mutedColor)),
                    const SizedBox(width: 4),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _pageSize,
                        isDense: true,
                        dropdownColor: p.headerBg,
                        style: TextStyle(fontSize: 11.5, color: p.titleColor, fontWeight: FontWeight.w600),
                        items: widget.pageSizeOptions
                            .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                            .toList(),
                        onChanged: (v) {
                          if (v != null && v != _pageSize) {
                            setState(() {
                              _pageSize = v;
                              _pageIndex = 0;
                            });
                            if (_vScrollController.hasClients) {
                              _vScrollController.jumpTo(0);
                            }
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    _pageNavBtn(
                      icon: LucideIcons.chevronsLeft,
                      tooltip: 'First page',
                      enabled: safePage > 0,
                      color: p.titleColor,
                      mutedColor: p.mutedColor,
                      onTap: () => _goToPage(0, totalPages),
                    ),
                    _pageNavBtn(
                      icon: LucideIcons.chevronLeft,
                      tooltip: 'Previous page',
                      enabled: safePage > 0,
                      color: p.titleColor,
                      mutedColor: p.mutedColor,
                      onTap: () => _goToPage(safePage - 1, totalPages),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        'Page ${safePage + 1} / $totalPages',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.titleColor),
                      ),
                    ),
                    _pageNavBtn(
                      icon: LucideIcons.chevronRight,
                      tooltip: 'Next page',
                      enabled: safePage < totalPages - 1,
                      color: p.titleColor,
                      mutedColor: p.mutedColor,
                      onTap: () => _goToPage(safePage + 1, totalPages),
                    ),
                    _pageNavBtn(
                      icon: LucideIcons.chevronsRight,
                      tooltip: 'Last page',
                      enabled: safePage < totalPages - 1,
                      color: p.titleColor,
                      mutedColor: p.mutedColor,
                      onTap: () => _goToPage(totalPages - 1, totalPages),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pageNavBtn({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required Color color,
    required Color mutedColor,
    required VoidCallback onTap,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 15, color: enabled ? color : mutedColor.withValues(alpha: 0.35)),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
    );
  }

  Alignment _align(TextAlign align) {
    switch (align) {
      case TextAlign.right:
        return Alignment.centerRight;
      case TextAlign.center:
        return Alignment.center;
      default:
        return Alignment.centerLeft;
    }
  }

  Widget _buildHeaderCell(
    int colIndex,
    AdminExcelColumn<T> col,
    double width,
    AdminTablePalette p,
  ) {
    final isSorted = _sortKey == col.key;
    final isResizeActive =
        _hoveredResizeIndex == colIndex || _draggingResizeIndex == colIndex;

    return SizedBox(
      width: width,
      height: 42,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: InkWell(
              onTap: col.comparator != null ? () => _onSort(col.key) : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: p.gridColor)),
                ),
                alignment: _align(col.align),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        col.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isSorted ? p.titleColor : p.mutedColor,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                    if (isSorted) ...[
                      const SizedBox(width: 4),
                      Icon(
                        _sortAsc ? LucideIcons.arrowUp : LucideIcons.arrowDown,
                        size: 12,
                        color: p.titleColor,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            bottom: 0,
            right: -4,
            width: 9,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              onEnter: (_) => setState(() => _hoveredResizeIndex = colIndex),
              onExit: (_) {
                if (_hoveredResizeIndex == colIndex) {
                  setState(() => _hoveredResizeIndex = null);
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTap: () {
                  setState(() => _colWidths[colIndex] = col.defaultWidth);
                },
                onHorizontalDragStart: (_) {
                  setState(() => _draggingResizeIndex = colIndex);
                },
                onHorizontalDragUpdate: (details) {
                  setState(() {
                    _colWidths[colIndex] =
                        (_colWidths[colIndex] + details.delta.dx)
                            .clamp(col.minWidth, 720.0);
                  });
                },
                onHorizontalDragEnd: (_) {
                  setState(() => _draggingResizeIndex = null);
                },
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: isResizeActive ? 2.5 : 1,
                    height: isResizeActive ? 30 : 20,
                    color: isResizeActive
                        ? const Color(0xFF3B8C6C)
                        : Colors.transparent,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared crisp cell text helper for [AdminExcelTable].
Widget adminExcelText(
  String text, {
  required Color color,
  FontWeight weight = FontWeight.w400,
  double fontSize = 12.5,
  bool monospace = false,
  bool tabular = false,
  TextAlign align = TextAlign.left,
}) {
  return Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    softWrap: false,
    textAlign: align,
    style: TextStyle(
      fontSize: fontSize,
      fontWeight: weight,
      color: color,
      fontFamily: monospace ? 'monospace' : null,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    ),
  );
}

/// Shared compact status pill badge for [AdminExcelTable].
Widget adminExcelPill(String label, Color fg, {Color? bg}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: bg ?? fg.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
    ),
  );
}

/// Shared compact filter dropdown for Admin table toolbars.
Widget adminFilterDropdown<T>({
  required String label,
  required T value,
  required double width,
  required AdminTablePalette p,
  required List<DropdownMenuItem<T>> items,
  required ValueChanged<T?> onChanged,
}) {
  return SizedBox(
    width: width,
    height: 38,
    child: DropdownButtonFormField<T>(
      key: ValueKey('$label-$value'),
      isExpanded: true,
      initialValue: value,
      dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
      style: TextStyle(
        fontSize: 12.5,
        color: p.titleColor,
        fontWeight: FontWeight.w500,
      ),
      iconEnabledColor: p.mutedColor,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(fontSize: 11, color: p.mutedColor),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        filled: true,
        fillColor: p.inputFill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: p.gridColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: p.gridColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF3B8C6C)),
        ),
      ),
      items: items,
      onChanged: onChanged,
    ),
  );
}

/// Shared compact search field for Admin table toolbars.
Widget adminTableSearchField({
  required TextEditingController controller,
  required String hint,
  required AdminTablePalette p,
  required VoidCallback onChanged,
  double width = 240,
}) {
  return SizedBox(
    width: width,
    height: 38,
    child: TextField(
      controller: controller,
      onChanged: (_) => onChanged(),
      style: TextStyle(fontSize: 13, color: p.titleColor),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 12.5, color: p.mutedColor),
        prefixIcon: Icon(LucideIcons.search, size: 15, color: p.mutedColor),
        suffixIcon: controller.text.isNotEmpty
            ? IconButton(
                icon: Icon(LucideIcons.x, size: 14, color: p.mutedColor),
                onPressed: () {
                  controller.clear();
                  onChanged();
                },
              )
            : null,
        filled: true,
        fillColor: p.inputFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: p.gridColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: p.gridColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF3B8C6C)),
        ),
      ),
    ),
  );
}
