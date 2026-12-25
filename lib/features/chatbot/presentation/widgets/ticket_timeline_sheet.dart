import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/constants/ticket_meta.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/services/supabase_service.dart';

/// Compact 4-stage visual progress bar shared across Client, Support & Admin ticket views.
class TicketStageProgressBar extends StatelessWidget {
  final String? status;
  final bool isDark;
  final bool useStaffLabels;

  const TicketStageProgressBar({
    super.key,
    required this.status,
    required this.isDark,
    this.useStaffLabels = false,
  });

  @override
  Widget build(BuildContext context) {
    final step = TicketMeta.stageStepIndex(status);
    final accent = TicketMeta.stageColor(status);
    final labels = useStaffLabels
        ? ['Reported', 'Investigating', status == 'awaiting_admin' ? 'Needs Admin' : 'Action', status == 'closed' ? 'Closed' : 'Resolved']
        : [
            context.tr('tkt_stage_reported'),
            context.tr('tkt_stage_investigating'),
            context.tr(status == 'awaiting_admin' ? 'tkt_stage_admin_review' : 'tkt_stage_waiting'),
            context.tr(status == 'closed' ? 'tkt_stage_closed' : 'tkt_stage_resolved'),
          ];

    return Row(
      children: List.generate(4, (i) {
        final active = i <= step;
        final isCurrent = i == step;
        return Expanded(
          child: Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: isCurrent ? 16 : 12,
                    height: isCurrent ? 16 : 12,
                    decoration: BoxDecoration(
                      color: active ? accent : (isDark ? Colors.white12 : Colors.grey.shade300),
                      shape: BoxShape.circle,
                      border: isCurrent ? Border.all(color: accent.withValues(alpha: 0.35), width: 3) : null,
                    ),
                    child: active
                        ? const Icon(Icons.check, size: 8, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w500,
                      color: isCurrent
                          ? accent
                          : (isDark ? Colors.white54 : AppColors.textGrey),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              if (i < 3)
                Expanded(
                  child: Container(
                    height: 2.5,
                    margin: const EdgeInsets.only(bottom: 14, left: 2, right: 2),
                    decoration: BoxDecoration(
                      color: i < step ? accent : (isDark ? Colors.white12 : Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        );
      }),
    );
  }
}

/// Opens a live-streaming modal bottom sheet showing every stage transition,
/// classification update, requery check, escalation, and note on a support ticket.
Future<void> showTicketTimelineSheet(
  BuildContext context, {
  required String ticketId,
  required Map<String, dynamic> ticketSnapshot,
  bool isStaffView = false,
  Future<void> Function(String note, bool isInternal)? onAddNote,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF141A1E)
        : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _TicketTimelineSheet(
      ticketId: ticketId,
      ticketSnapshot: ticketSnapshot,
      isStaffView: isStaffView,
      onAddNote: onAddNote,
    ),
  );
}

class _TicketTimelineSheet extends StatefulWidget {
  final String ticketId;
  final Map<String, dynamic> ticketSnapshot;
  final bool isStaffView;
  final Future<void> Function(String note, bool isInternal)? onAddNote;

  const _TicketTimelineSheet({
    required this.ticketId,
    required this.ticketSnapshot,
    required this.isStaffView,
    this.onAddNote,
  });

  @override
  State<_TicketTimelineSheet> createState() => _TicketTimelineSheetState();
}

class _TicketTimelineSheetState extends State<_TicketTimelineSheet> {
  final TextEditingController _noteCtrl = TextEditingController();
  StreamSubscription? _sub;
  List<Map<String, dynamic>> _events = [];
  bool _loading = true;
  bool _isInternal = false;
  bool _savingNote = false;

  @override
  void initState() {
    super.initState();
    _subscribeEvents();
  }

  void _subscribeEvents() {
    _sub = SupabaseService.client
        .from('support_ticket_events')
        .stream(primaryKey: ['id'])
        .eq('ticket_id', widget.ticketId)
        .order('created_at', ascending: true)
        .listen(
          (rows) {
            if (!mounted) return;
            setState(() {
              _events = rows
                  .where((e) => widget.isStaffView || e['is_internal'] != true)
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList();
              _events.sort((a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()));
              _loading = false;
            });
          },
          onError: (e) {
            debugPrint('Ticket timeline stream error: $e');
            if (mounted) setState(() => _loading = false);
          },
        );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitNote() async {
    final text = _noteCtrl.text.trim();
    if (text.isEmpty || widget.onAddNote == null) return;
    setState(() => _savingNote = true);
    try {
      await widget.onAddNote!(text, _isInternal);
      _noteCtrl.clear();
    } finally {
      if (mounted) setState(() => _savingNote = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : AppColors.textDark;
    final muted = isDark ? Colors.white60 : AppColors.textGrey;
    final status = (widget.ticketSnapshot['status'] ?? 'escalated').toString();
    final category = (widget.ticketSnapshot['issue_category'] ?? 'general').toString();
    final priority = (widget.ticketSnapshot['priority'] ?? 'normal').toString();
    final stageColor = TicketMeta.stageColor(status);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              widget.ticketId,
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: titleColor, fontFamily: 'monospace'),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: stageColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                widget.isStaffView
                                    ? TicketMeta.stageStaffLabel(status).toUpperCase()
                                    : context.tr(TicketMeta.stageLocalizationKey(status)).toUpperCase(),
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: stageColor),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _miniTag(
                              TicketMeta.categoryIcon(category),
                              widget.isStaffView
                                  ? TicketMeta.categoryLabel(category)
                                  : context.tr(TicketMeta.categoryLocalizationKey(category)),
                              isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                              isDark ? Colors.white70 : AppColors.textDark,
                            ),
                            if (widget.isStaffView)
                              _miniTag(
                                LucideIcons.flag,
                                priority.toUpperCase(),
                                TicketMeta.priorityColor(priority).withValues(alpha: 0.14),
                                TicketMeta.priorityColor(priority),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(LucideIcons.x, color: muted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: TicketStageProgressBar(
                status: status,
                isDark: isDark,
                useStaffLabels: widget.isStaffView,
              ),
            ),
            const Divider(height: 16),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: AppColors.primaryForest))
                  : _events.isEmpty
                      ? Center(
                          child: Text(
                            context.tr('tkt_no_timeline'),
                            style: TextStyle(fontSize: 13, color: muted),
                          ),
                        )
                      : ListView.builder(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                          itemCount: _events.length,
                          itemBuilder: (_, idx) {
                            final ev = _events[idx];
                            final isLast = idx == _events.length - 1;
                            final type = (ev['event_type'] ?? 'note').toString();
                            final isInternal = ev['is_internal'] == true;
                            final color = ev['to_status'] != null
                                ? TicketMeta.stageColor(ev['to_status'].toString())
                                : (isInternal ? Colors.amber : AppColors.primaryForest);
                            final dt = DateTime.tryParse((ev['created_at'] ?? '').toString())?.toLocal();
                            final timeLabel = dt != null ? DateFormat('MMM d, hh:mm a').format(dt) : '';

                            return IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Column(
                                    children: [
                                      Container(
                                        width: 28,
                                        height: 28,
                                        decoration: BoxDecoration(
                                          color: color.withValues(alpha: 0.16),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: color.withValues(alpha: 0.5)),
                                        ),
                                        child: Icon(TicketMeta.eventIcon(type), size: 13, color: color),
                                      ),
                                      if (!isLast)
                                        Expanded(
                                          child: Container(
                                            width: 2,
                                            color: isDark ? Colors.white12 : Colors.grey.shade200,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(bottom: 16),
                                      child: Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: isInternal
                                              ? Colors.amber.withValues(alpha: isDark ? 0.10 : 0.08)
                                              : (isDark ? const Color(0xFF1B2328) : const Color(0xFFF8FAFC)),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: isInternal
                                                ? Colors.amber.withValues(alpha: 0.35)
                                                : (isDark ? Colors.white10 : Colors.grey.shade200),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${ev['actor_name'] ?? 'System'} • ${(ev['actor_role'] ?? 'system').toString().toUpperCase()}',
                                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: muted),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (isInternal)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: Colors.amber.withValues(alpha: 0.2),
                                                      borderRadius: BorderRadius.circular(6),
                                                    ),
                                                    child: const Text(
                                                      'INTERNAL',
                                                      style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: Colors.amber),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 5),
                                            Text(
                                              (ev['summary'] ?? '').toString(),
                                              style: TextStyle(fontSize: 12.5, height: 1.35, color: titleColor),
                                            ),
                                            if (timeLabel.isNotEmpty) ...[
                                              const SizedBox(height: 5),
                                              Text(timeLabel, style: TextStyle(fontSize: 10, color: muted)),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
            if (widget.isStaffView && widget.onAddNote != null) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        ChoiceChip(
                          showCheckmark: false,
                          label: const Text('Public (Visible to Client)', style: TextStyle(fontSize: 10.5)),
                          selected: !_isInternal,
                          selectedColor: AppColors.primaryForest,
                          labelStyle: TextStyle(color: !_isInternal ? Colors.white : titleColor),
                          onSelected: (_) => setState(() => _isInternal = false),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          showCheckmark: false,
                          label: const Text('Internal Only (Staff)', style: TextStyle(fontSize: 10.5)),
                          selected: _isInternal,
                          selectedColor: Colors.amber.shade800,
                          labelStyle: TextStyle(color: _isInternal ? Colors.white : titleColor),
                          onSelected: (_) => setState(() => _isInternal = true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _noteCtrl,
                            decoration: InputDecoration(
                              hintText: _isInternal
                                  ? 'Log private staff note...'
                                  : 'Log progress update for client & Admin...',
                              filled: true,
                              fillColor: isDark ? const Color(0xFF1E262B) : const Color(0xFFF3F5F7),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _savingNote ? null : _submitNote,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _isInternal ? Colors.amber.shade800 : AppColors.primaryForest,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(52, 42),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: _savingNote
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(LucideIcons.send, size: 16),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniTag(IconData icon, String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: fg),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg)),
        ],
      ),
    );
  }
}
