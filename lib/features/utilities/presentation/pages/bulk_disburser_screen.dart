import 'package:flutter/material.dart';
import 'package:mspay/features/utilities/presentation/pages/bulk_subscription_screen.dart';

/// Backwards-compatible wrapper that now opens the Bulk Subscriptions workflow.
class BulkDisburserScreen extends StatelessWidget {
  const BulkDisburserScreen({super.key});

  @override
  Widget build(BuildContext context) => const BulkSubscriptionScreen();
}
