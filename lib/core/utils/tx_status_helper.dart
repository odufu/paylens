import 'package:flutter/material.dart';
import 'package:mspay/core/presentation/widgets/branded_spinner.dart';

class QuickConfirmResult {
  /// `'success'`, `'failed'`, or `'pending'`.
  final String status;
  final String? remark;
  final String? token;
  final String? carddetails;

  const QuickConfirmResult({
    required this.status,
    this.remark,
    this.token,
    this.carddetails,
  });

  bool get isSuccess => status == 'success';
  bool get isFailed => status == 'failed';
  bool get isPending => status == 'pending';
}

/// Fast, bounded confirmation helper so customers never wait through long
/// upstream polling loops. Checks at most [maxAttempts] times spaced by
/// [interval] (default 2 x 1.8s = ~3.6s wait + server requery timeout),
/// updating [BrandedLoadingOverlay]'s progress bar in place.
Future<QuickConfirmResult> quickConfirmPending(
  BuildContext context, {
  required String? vendorReference,
  required Future<Map<String, dynamic>?> Function(String ref) requeryFn,
  int maxAttempts = 2,
  Duration interval = const Duration(milliseconds: 1800),
}) async {
  final ref = vendorReference?.trim() ?? '';
  if (ref.isEmpty) {
    return const QuickConfirmResult(status: 'pending');
  }

  String? lastRemark;
  for (int attempt = 1; attempt <= maxAttempts; attempt++) {
    if (!context.mounted) break;
    final progress = 0.50 + ((attempt - 1) / maxAttempts) * 0.30;
    BrandedLoadingOverlay.show(
      context,
      message: 'Confirming delivery ($attempt of $maxAttempts)...',
      progress: progress,
    );
    await Future.delayed(interval);
    if (!context.mounted) break;

    try {
      final res = await requeryFn(ref);
      final status = res?['status']?.toString().toLowerCase();
      final remark = res?['remark']?.toString();
      if (remark != null && remark.isNotEmpty) {
        lastRemark = remark;
      }
      if (status == 'success') {
        return QuickConfirmResult(
          status: 'success',
          remark: lastRemark,
          token: res?['token']?.toString(),
          carddetails: res?['carddetails']?.toString(),
        );
      }
      if (status == 'failed') {
        return QuickConfirmResult(
          status: 'failed',
          remark: lastRemark,
        );
      }
    } catch (e) {
      debugPrint('quickConfirmPending attempt $attempt error: $e');
    }
  }

  return QuickConfirmResult(status: 'pending', remark: lastRemark);
}
