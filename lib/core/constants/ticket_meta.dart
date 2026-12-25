import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';

/// Shared classification, stage lifecycle & priority metadata for PayLenze Customer Care.
/// Used identically across Client ("My Tickets" / Chat), Support Desk, and Admin Console.
class TicketMeta {
  static const List<String> categories = [
    'pending_bill',
    'failed_debit',
    'missing_token',
    'wallet_funding',
    'p2p_transfer',
    'budget_schedule',
    'pin_security',
    'kyc_tier',
    'account_bug',
    'general',
  ];

  static const List<String> stages = [
    'escalated',
    'in_progress',
    'waiting_customer',
    'awaiting_admin',
    'resolved',
    'closed',
  ];

  static const List<String> priorities = [
    'low',
    'normal',
    'high',
    'urgent',
  ];

  static String categoryLabel(String? code) {
    switch ((code ?? 'general').toLowerCase()) {
      case 'pending_bill':
        return 'Pending Bill';
      case 'failed_debit':
        return 'Failed Debit / Refund';
      case 'missing_token':
        return 'Missing Token / e-PIN';
      case 'wallet_funding':
        return 'Wallet Funding';
      case 'p2p_transfer':
        return 'P2P Transfer';
      case 'budget_schedule':
        return 'Budget / Bulk Schedule';
      case 'pin_security':
        return 'PIN / Security';
      case 'kyc_tier':
        return 'KYC / BVN Tier 2';
      case 'account_bug':
        return 'App Bug / Other';
      default:
        return 'General Inquiry';
    }
  }

  static String categoryLocalizationKey(String? code) {
    switch ((code ?? 'general').toLowerCase()) {
      case 'pending_bill':
        return 'tkt_cat_pending_bill';
      case 'failed_debit':
        return 'tkt_cat_failed_debit';
      case 'missing_token':
        return 'tkt_cat_missing_token';
      case 'wallet_funding':
        return 'tkt_cat_wallet_funding';
      case 'p2p_transfer':
        return 'tkt_cat_p2p_transfer';
      case 'budget_schedule':
        return 'tkt_cat_budget_schedule';
      case 'pin_security':
        return 'tkt_cat_pin_security';
      case 'kyc_tier':
        return 'tkt_cat_kyc_tier';
      case 'account_bug':
        return 'tkt_cat_account_bug';
      default:
        return 'tkt_cat_general';
    }
  }

  static IconData categoryIcon(String? code) {
    switch ((code ?? 'general').toLowerCase()) {
      case 'pending_bill':
        return LucideIcons.clock;
      case 'failed_debit':
        return LucideIcons.rotateCcw;
      case 'missing_token':
        return LucideIcons.keyRound;
      case 'wallet_funding':
        return LucideIcons.wallet;
      case 'p2p_transfer':
        return LucideIcons.arrowLeftRight;
      case 'budget_schedule':
        return LucideIcons.calendarClock;
      case 'pin_security':
        return LucideIcons.shieldAlert;
      case 'kyc_tier':
        return LucideIcons.badgeCheck;
      case 'account_bug':
        return LucideIcons.bug;
      default:
        return LucideIcons.helpCircle;
    }
  }

  static String stageLabel(String? status) {
    switch ((status ?? 'escalated').toLowerCase()) {
      case 'escalated':
        return 'Reported';
      case 'in_progress':
        return 'Investigating';
      case 'waiting_customer':
        return 'Awaiting You';
      case 'awaiting_admin':
        return 'Admin Review';
      case 'resolved':
        return 'Resolved';
      case 'closed':
        return 'Closed';
      default:
        return 'Reported';
    }
  }

  static String stageStaffLabel(String? status) {
    switch ((status ?? 'escalated').toLowerCase()) {
      case 'escalated':
        return 'Reported / New';
      case 'in_progress':
        return 'Investigating';
      case 'waiting_customer':
        return 'Waiting Customer';
      case 'awaiting_admin':
        return 'Needs Admin';
      case 'resolved':
        return 'Resolved';
      case 'closed':
        return 'Closed';
      default:
        return 'Reported / New';
    }
  }

  static String stageLocalizationKey(String? status) {
    switch ((status ?? 'escalated').toLowerCase()) {
      case 'escalated':
        return 'tkt_stage_reported';
      case 'in_progress':
        return 'tkt_stage_investigating';
      case 'waiting_customer':
        return 'tkt_stage_waiting';
      case 'awaiting_admin':
        return 'tkt_stage_admin_review';
      case 'resolved':
        return 'tkt_stage_resolved';
      case 'closed':
        return 'tkt_stage_closed';
      default:
        return 'tkt_stage_reported';
    }
  }

  static Color stageColor(String? status) {
    switch ((status ?? 'escalated').toLowerCase()) {
      case 'escalated':
        return Colors.orange;
      case 'in_progress':
        return const Color(0xFF3B82F6);
      case 'waiting_customer':
        return const Color(0xFF8B5CF6);
      case 'awaiting_admin':
        return AppColors.errorRed;
      case 'resolved':
        return AppColors.successGreen;
      case 'closed':
        return const Color(0xFF64748B);
      default:
        return Colors.orange;
    }
  }

  /// 0..3 index for compact 4-step customer progress indicator.
  static int stageStepIndex(String? status) {
    switch ((status ?? 'escalated').toLowerCase()) {
      case 'escalated':
        return 0;
      case 'in_progress':
        return 1;
      case 'waiting_customer':
      case 'awaiting_admin':
        return 2;
      case 'resolved':
      case 'closed':
        return 3;
      default:
        return 0;
    }
  }

  static bool isOpen(String? status) {
    final s = (status ?? 'escalated').toLowerCase();
    return s != 'resolved' && s != 'closed';
  }

  static Color priorityColor(String? priority) {
    switch ((priority ?? 'normal').toLowerCase()) {
      case 'urgent':
        return AppColors.errorRed;
      case 'high':
        return Colors.deepOrange;
      case 'low':
        return const Color(0xFF64748B);
      default:
        return const Color(0xFF3B82F6);
    }
  }

  static IconData eventIcon(String? eventType) {
    switch ((eventType ?? 'note').toLowerCase()) {
      case 'reported':
        return LucideIcons.flag;
      case 'claimed':
        return LucideIcons.userCheck;
      case 'classified':
        return LucideIcons.tag;
      case 'priority_changed':
        return LucideIcons.alertTriangle;
      case 'requery':
        return LucideIcons.refreshCw;
      case 'escalated_admin':
        return LucideIcons.shieldAlert;
      case 'admin_decision':
        return LucideIcons.gavel;
      case 'resolved':
        return LucideIcons.checkCircle2;
      case 'closed':
        return LucideIcons.archive;
      case 'reopened':
        return LucideIcons.rotateCcw;
      default:
        return LucideIcons.messageSquareText;
    }
  }

  static String inferCategoryFromText(String? text) {
    final s = (text ?? '').toLowerCase();
    if (s.contains('pending')) return 'pending_bill';
    if (s.contains('failed') || s.contains('refund') || s.contains('debit')) return 'failed_debit';
    if (s.contains('token') || s.contains('epin') || s.contains('e-pin') || s.contains('waec') || s.contains('jamb')) {
      return 'missing_token';
    }
    if (s.contains('fund') || s.contains('deposit') || s.contains('paystack')) return 'wallet_funding';
    if (s.contains('transfer') || s.contains('p2p')) return 'p2p_transfer';
    if (s.contains('budget') || s.contains('schedule') || s.contains('bulk')) return 'budget_schedule';
    if (s.contains('pin') || s.contains('lock') || s.contains('fraud')) return 'pin_security';
    if (s.contains('kyc') || s.contains('bvn') || s.contains('tier')) return 'kyc_tier';
    return 'general';
  }
}
