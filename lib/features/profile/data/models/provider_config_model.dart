class ProviderConfigModel {
  final String id;
  final String name;
  final String category; // 'vending', 'payment', 'kyc'
  final bool isActive;
  final bool isPrimary;
  final String environment; // 'live', 'sandbox'
  final String apiKey;
  final String publicKey;
  final String secretKey;
  final String userIdVal;
  final String baseUrl;
  final String webhookSecret;
  final List<String> serviceVerticals;
  final double adminProfitMarginPct;
  final double cashbackLensePointsPct;
  final double referralBonusPct;
  final DateTime? updatedAt;

  ProviderConfigModel({
    required this.id,
    required this.name,
    required this.category,
    required this.isActive,
    required this.isPrimary,
    required this.environment,
    required this.apiKey,
    required this.publicKey,
    required this.secretKey,
    required this.userIdVal,
    required this.baseUrl,
    required this.webhookSecret,
    required this.serviceVerticals,
    this.adminProfitMarginPct = 1.5,
    this.cashbackLensePointsPct = 0.5,
    this.referralBonusPct = 0.2,
    this.updatedAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'is_active': isActive,
      'is_primary': isPrimary,
      'environment': environment,
      'api_key': apiKey,
      'public_key': publicKey,
      'secret_key': secretKey,
      'user_id_val': userIdVal,
      'base_url': baseUrl,
      'webhook_secret': webhookSecret,
      'service_verticals': serviceVerticals,
      'admin_profit_margin_pct': adminProfitMarginPct,
      'cashback_lensepoints_pct': cashbackLensePointsPct,
      'referral_bonus_pct': referralBonusPct,
      'updated_at': updatedAt?.toIso8601String() ?? DateTime.now().toIso8601String(),
    };
  }

  factory ProviderConfigModel.fromJson(Map<String, dynamic> json) {
    List<String> verticals = [];
    if (json['service_verticals'] != null) {
      if (json['service_verticals'] is List) {
        verticals = List<String>.from(json['service_verticals'].map((e) => e.toString()));
      }
    }

    return ProviderConfigModel(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      category: json['category'] ?? 'vending',
      isActive: json['is_active'] ?? true,
      isPrimary: json['is_primary'] ?? false,
      environment: json['environment'] ?? 'live',
      apiKey: json['api_key'] ?? '',
      publicKey: json['public_key'] ?? '',
      secretKey: json['secret_key'] ?? '',
      userIdVal: json['user_id_val'] ?? '',
      baseUrl: json['base_url'] ?? '',
      webhookSecret: json['webhook_secret'] ?? '',
      serviceVerticals: verticals,
      adminProfitMarginPct: (json['admin_profit_margin_pct'] as num?)?.toDouble() ?? 1.5,
      cashbackLensePointsPct: (json['cashback_lensepoints_pct'] as num?)?.toDouble() ?? 0.5,
      referralBonusPct: (json['referral_bonus_pct'] as num?)?.toDouble() ?? 0.2,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'].toString()) : null,
    );
  }

  ProviderConfigModel copyWith({
    String? id,
    String? name,
    String? category,
    bool? isActive,
    bool? isPrimary,
    String? environment,
    String? apiKey,
    String? publicKey,
    String? secretKey,
    String? userIdVal,
    String? baseUrl,
    String? webhookSecret,
    List<String>? serviceVerticals,
    double? adminProfitMarginPct,
    double? cashbackLensePointsPct,
    double? referralBonusPct,
    DateTime? updatedAt,
  }) {
    return ProviderConfigModel(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      isActive: isActive ?? this.isActive,
      isPrimary: isPrimary ?? this.isPrimary,
      environment: environment ?? this.environment,
      apiKey: apiKey ?? this.apiKey,
      publicKey: publicKey ?? this.publicKey,
      secretKey: secretKey ?? this.secretKey,
      userIdVal: userIdVal ?? this.userIdVal,
      baseUrl: baseUrl ?? this.baseUrl,
      webhookSecret: webhookSecret ?? this.webhookSecret,
      serviceVerticals: serviceVerticals ?? this.serviceVerticals,
      adminProfitMarginPct: adminProfitMarginPct ?? this.adminProfitMarginPct,
      cashbackLensePointsPct: cashbackLensePointsPct ?? this.cashbackLensePointsPct,
      referralBonusPct: referralBonusPct ?? this.referralBonusPct,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
