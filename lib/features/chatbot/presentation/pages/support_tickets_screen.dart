import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/constants/ticket_meta.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/features/chatbot/presentation/pages/chatbot_screen.dart';
import 'package:mspay/features/chatbot/presentation/widgets/ticket_timeline_sheet.dart';

/// Client-facing Support Ticket Tracker ("My Issues").
/// Lets customers classify new issues, track live stages & actions taken on each ticket,
/// inspect the shared Resolution Timeline, reopen resolved tickets, or jump straight into chat.
class SupportTicketsScreen extends StatefulWidget {
  const SupportTicketsScreen({super.key});

  @override
  State<SupportTicketsScreen> createState() => _SupportTicketsScreenState();
}

class _SupportTicketsScreenState extends State<SupportTicketsScreen> {
  StreamSubscription? _sub;
  List<Map<String, dynamic>> _tickets = [];
  bool _isLoading = true;
  String _filter = 'all'; // 'all' | 'open' | 'resolved'

  @override
  void initState() {
    super.initState();
    _listenMyTickets();
  }

  void _listenMyTickets() {
    final uid = SupabaseService.client.auth.currentUser?.id;
    if (uid == null) {
      setState(() => _isLoading = false);
      return;
    }

    _sub = SupabaseService.client
        .from('support_tickets')
        .stream(primaryKey: ['id'])
        .eq('profile_id', uid)
        .order('updated_at', ascending: false)
        .listen(
          (rows) {
            if (!mounted) return;
            setState(() {
              _tickets = rows.map((r) => Map<String, dynamic>.from(r)).toList();
              _isLoading = false;
            });
          },
          onError: (e) {
            debugPrint('SupportTickets stream error: $e');
            if (mounted) setState(() => _isLoading = false);
          },
        );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _openNewIssueSheet() async {
    String category = 'pending_bill';
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    bool submitting = false;

    final created = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF141A1E)
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.headphones,
                        color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ctx.tr('tkt_new_issue'),
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(LucideIcons.x),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: InputDecoration(
                      labelText: ctx.tr('tkt_category_label'),
                      prefixIcon: Icon(TicketMeta.categoryIcon(category), size: 18),
                    ),
                    items: TicketMeta.categories
                        .where((c) => c != 'general')
                        .map((c) => DropdownMenuItem(
                              value: c,
                              child: Text(ctx.tr(TicketMeta.categoryLocalizationKey(c))),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setSheet(() => category = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: ctx.tr('tkt_subject_label'),
                      hintText: ctx.tr('tkt_subject_hint'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: ctx.tr('tkt_details_label'),
                      hintText: ctx.tr('tkt_details_hint'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: submitting
                          ? null
                          : () async {
                              final uid = SupabaseService.client.auth.currentUser?.id;
                              if (uid == null) return;
                              final t = titleCtrl.text.trim().isEmpty
                                  ? ctx.tr(TicketMeta.categoryLocalizationKey(category))
                                  : titleCtrl.text.trim();
                              final d = descCtrl.text.trim();
                              if (d.isEmpty) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(content: Text(ctx.trRead('tkt_details_required'))),
                                );
                                return;
                              }
                              setSheet(() => submitting = true);
                              try {
                                final id = '#TKT-${Random().nextInt(89999) + 10000}';
                                await SupabaseService.client.from('support_tickets').insert({
                                  'id': id,
                                  'profile_id': uid,
                                  'title': t,
                                  'description': d,
                                  'issue_category': category,
                                  'status': 'escalated',
                                  'priority': 'normal',
                                  'admin_unread': true,
                                  'user_unread': false,
                                });
                                await SupabaseService.client.from('support_messages').insert({
                                  'ticket_id': id,
                                  'sender_id': uid,
                                  'message': d,
                                  'is_admin': false,
                                });
                                if (ctx.mounted) {
                                  Navigator.pop(ctx, {'id': id, 'title': t, 'category': category});
                                }
                              } catch (e) {
                                setSheet(() => submitting = false);
                                if (ctx.mounted) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(content: Text('Failed: $e'), backgroundColor: AppColors.errorRed),
                                  );
                                }
                              }
                            },
                      icon: submitting
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(LucideIcons.send, size: 16),
                      label: Text(ctx.tr('tkt_submit_issue'), style: const TextStyle(fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isDark ? const Color(0xFF0E6B47) : AppColors.primaryForest,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    titleCtrl.dispose();
    descCtrl.dispose();

    if (created != null && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatbotScreen(
            ticketId: created['id'].toString(),
            initialCategory: created['category'].toString(),
          ),
        ),
      );
    }
  }

  Future<void> _reopenTicket(String ticketId) async {
    try {
      await SupabaseService.client.rpc('customer_reopen_ticket', params: {
        'p_ticket_id': ticketId,
        'p_reason': 'Customer reopened this ticket for further assistance.',
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.trRead('tkt_reopened_msg')), backgroundColor: AppColors.primaryForest),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reopen: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _tickets.where((t) {
      final open = TicketMeta.isOpen(t['status']?.toString());
      if (_filter == 'open') return open;
      if (_filter == 'resolved') return !open;
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('tkt_my_tickets'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewIssueSheet,
        backgroundColor: AppColors.primaryForest,
        foregroundColor: Colors.white,
        icon: const Icon(LucideIcons.plus),
        label: Text(context.tr('tkt_new_issue')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(
                  children: [
                    _chip('all', '${context.tr('all')} (${_tickets.length})', isDark),
                    const SizedBox(width: 8),
                    _chip(
                      'open',
                      '${context.tr('tkt_filter_open')} (${_tickets.where((t) => TicketMeta.isOpen(t['status']?.toString())).length})',
                      isDark,
                    ),
                    const SizedBox(width: 8),
                    _chip(
                      'resolved',
                      '${context.tr('tkt_stage_resolved')} (${_tickets.where((t) => !TicketMeta.isOpen(t['status']?.toString())).length})',
                      isDark,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: AppColors.primaryForest))
                    : filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(LucideIcons.checkCheck, size: 48, color: AppColors.primaryForest.withValues(alpha: 0.5)),
                                  const SizedBox(height: 12),
                                  Text(
                                    context.tr('tkt_empty_title'),
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    context.tr('tkt_empty_sub'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 12.5, color: AppColors.textGrey),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 90),
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final t = filtered[idx];
                              final status = (t['status'] ?? 'escalated').toString();
                              final category = (t['issue_category'] ?? 'general').toString();
                              final stageColor = TicketMeta.stageColor(status);
                              final dt = DateTime.tryParse((t['updated_at'] ?? t['created_at'] ?? '').toString())?.toLocal();
                              final timeStr = dt != null ? DateFormat('MMM d, hh:mm a').format(dt) : '';
                              final unread = t['user_unread'] == true;

                              return Card(
                                elevation: 0,
                                margin: const EdgeInsets.only(bottom: 12),
                                color: isDark ? const Color(0xFF161D22) : Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(
                                    color: unread
                                        ? AppColors.primaryForest
                                        : (isDark ? Colors.white10 : Colors.grey.shade200),
                                    width: unread ? 1.5 : 1,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: stageColor.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Icon(TicketMeta.categoryIcon(category), size: 16, color: stageColor),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Text(
                                                      (t['id'] ?? '').toString(),
                                                      style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', fontWeight: FontWeight.w800),
                                                    ),
                                                    if (unread) ...[
                                                      const SizedBox(width: 6),
                                                      Container(
                                                        width: 8,
                                                        height: 8,
                                                        decoration: const BoxDecoration(color: AppColors.errorRed, shape: BoxShape.circle),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                                Text(
                                                  context.tr(TicketMeta.categoryLocalizationKey(category)),
                                                  style: TextStyle(fontSize: 11, color: isDark ? Colors.white60 : AppColors.textGrey),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: stageColor.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              context.tr(TicketMeta.stageLocalizationKey(status)).toUpperCase(),
                                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: stageColor),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        (t['title'] ?? 'Support Ticket').toString(),
                                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
                                      ),
                                      if ((t['resolution_note'] ?? '').toString().trim().isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          t['resolution_note'].toString(),
                                          style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : AppColors.textGrey),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                      const SizedBox(height: 12),
                                      TicketStageProgressBar(status: status, isDark: isDark),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          Text(timeStr, style: const TextStyle(fontSize: 10.5, color: AppColors.textGrey)),
                                          const Spacer(),
                                          TextButton.icon(
                                            onPressed: () => showTicketTimelineSheet(
                                              context,
                                              ticketId: t['id'].toString(),
                                              ticketSnapshot: t,
                                            ),
                                            icon: const Icon(LucideIcons.history, size: 14),
                                            label: Text(context.tr('tkt_track_progress'), style: const TextStyle(fontSize: 12)),
                                          ),
                                          const SizedBox(width: 4),
                                          if (!TicketMeta.isOpen(status))
                                            OutlinedButton(
                                              onPressed: () => _reopenTicket(t['id'].toString()),
                                              child: Text(context.tr('tkt_reopen'), style: const TextStyle(fontSize: 11.5)),
                                            )
                                          else
                                            ElevatedButton.icon(
                                              onPressed: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => ChatbotScreen(
                                                    ticketId: t['id'].toString(),
                                                    transactionId: t['transaction_id']?.toString(),
                                                  ),
                                                ),
                                              ),
                                              icon: const Icon(LucideIcons.messageSquare, size: 13),
                                              label: Text(context.tr('tkt_open_chat'), style: const TextStyle(fontSize: 11.5)),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: AppColors.primaryForest,
                                                foregroundColor: Colors.white,
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String key, String label, bool isDark) {
    final selected = _filter == key;
    return ChoiceChip(
      showCheckmark: false,
      label: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
      selected: selected,
      selectedColor: AppColors.primaryForest,
      labelStyle: TextStyle(color: selected ? Colors.white : (isDark ? Colors.white70 : AppColors.textDark)),
      onSelected: (_) => setState(() => _filter = key),
    );
  }
}
