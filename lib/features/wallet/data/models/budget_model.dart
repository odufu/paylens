class BudgetModel {
  final String id;
  final String profileId;
  final String title;
  final double amount;
  final String serviceType; // 'Data', 'Cable TV', 'Electricity', 'Betting', 'WAEC', 'JAMB'
  final String? providerName;
  final String? target;
  final String? variationCode;
  final bool isAutomatic;
  final String frequency; // 'one_time', 'daily', 'weekly', 'monthly'
  final DateTime? nextRunDate;
  final String status; // 'active', 'completed', 'cancelled'
  final double? subscriptionCost;
  final DateTime createdAt;
  final DateTime? lastRunAt;
  final String? lastError;
  final int attemptCount;

  BudgetModel({
    required this.id,
    required this.profileId,
    required this.title,
    required this.amount,
    required this.serviceType,
    this.providerName,
    this.target,
    this.variationCode,
    required this.isAutomatic,
    required this.frequency,
    this.nextRunDate,
    required this.status,
    this.subscriptionCost,
    required this.createdAt,
    this.lastRunAt,
    this.lastError,
    this.attemptCount = 0,
  });

  factory BudgetModel.fromJson(Map<String, dynamic> json) {
    return BudgetModel(
      id: json['id'] as String,
      profileId: json['profile_id'] as String,
      title: json['title'] as String,
      amount: (json['amount'] as num).toDouble(),
      serviceType: json['service_type'] as String,
      providerName: json['provider_name'] as String?,
      target: json['target'] as String?,
      variationCode: json['variation_code'] as String?,
      isAutomatic: json['is_automatic'] as bool? ?? false,
      frequency: json['frequency'] as String? ?? 'one_time',
      nextRunDate: json['next_run_date'] != null
          ? DateTime.parse(json['next_run_date'] as String).toLocal()
          : null,
      status: json['status'] as String? ?? 'active',
      subscriptionCost: json['subscription_cost'] != null ? (json['subscription_cost'] as num).toDouble() : null,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      lastRunAt: json['last_run_at'] != null
          ? DateTime.parse(json['last_run_at'] as String).toLocal()
          : null,
      lastError: json['last_error'] as String?,
      attemptCount: (json['attempt_count'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'profile_id': profileId,
      'title': title,
      'amount': amount,
      'service_type': serviceType,
      'provider_name': providerName,
      'target': target,
      'variation_code': variationCode,
      'is_automatic': isAutomatic,
      'frequency': frequency,
      'next_run_date': nextRunDate?.toUtc().toIso8601String(),
      'status': status,
      'subscription_cost': subscriptionCost,
      'created_at': createdAt.toUtc().toIso8601String(),
      if (lastRunAt != null) 'last_run_at': lastRunAt!.toUtc().toIso8601String(),
      if (lastError != null) 'last_error': lastError,
      'attempt_count': attemptCount,
    };
  }
}
