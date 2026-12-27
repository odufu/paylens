class OrganizationModel {
  final String id;
  final String ownerId;
  final String companyName;
  final String businessType;
  final String? industry;
  final String? rcNumber;
  final String? tin;
  final String? companyEmail;
  final String? companyPhone;
  final String? address;
  final String? city;
  final String? state;
  final String staffSize;
  final String? website;
  final String? contactPersonName;
  final double monthlyBudgetTarget;
  final String? logoUrl;
  final String status;
  final DateTime? createdAt;

  const OrganizationModel({
    required this.id,
    required this.ownerId,
    required this.companyName,
    this.businessType = 'company',
    this.industry,
    this.rcNumber,
    this.tin,
    this.companyEmail,
    this.companyPhone,
    this.address,
    this.city,
    this.state,
    this.staffSize = '1-10',
    this.website,
    this.contactPersonName,
    this.monthlyBudgetTarget = 0.0,
    this.logoUrl,
    this.status = 'active',
    this.createdAt,
  });

  static const Map<String, String> businessTypes = {
    'company': 'Company / SME',
    'church': 'Church / Ministry',
    'school': 'School / College',
    'logistics': 'Logistics / Fleet',
    'hospitality': 'Hotel / Short-let',
    'estate': 'Estate / Facility',
    'ngo': 'NGO / Foundation',
    'clinic': 'Clinic / Hospital',
    'other': 'Other Organization',
  };

  static const List<String> staffSizeOptions = [
    '1-10',
    '11-50',
    '51-200',
    '201-500',
    '500+',
  ];

  static const List<String> nigerianStates = [
    'Abia', 'Adamawa', 'Akwa Ibom', 'Anambra', 'Bauchi', 'Bayelsa',
    'Benue', 'Borno', 'Cross River', 'Delta', 'Ebonyi', 'Edo',
    'Ekiti', 'Enugu', 'FCT - Abuja', 'Gombe', 'Imo', 'Jigawa',
    'Kaduna', 'Kano', 'Katsina', 'Kebbi', 'Kogi', 'Kwara',
    'Lagos', 'Nasarawa', 'Niger', 'Ogun', 'Ondo', 'Osun',
    'Oyo', 'Plateau', 'Rivers', 'Sokoto', 'Taraba', 'Yobe', 'Zamfara',
  ];

  static const Map<String, String> electricityProviders = {
    'abuja-electric': 'AEDC — Abuja Electric',
    'ikeja-electric': 'IKEDC — Ikeja Electric',
    'eko-electric': 'EKEDC — Eko Electric',
    'ibadan-electric': 'IBEDC — Ibadan Electric',
    'kano-electric': 'KEDCO — Kano Electric',
    'port-harcourt': 'PHED — Port Harcourt Electric',
    'jos-electric': 'JED — Jos Electric',
    'kaduna-electric': 'KAEDCO — Kaduna Electric',
    'enugu-electric': 'EEDC — Enugu Electric',
    'benin-electric': 'BEDC — Benin Electric',
    'yola-electric': 'YEDC — Yola Electric',
    'aba-electric': 'ABA Electric',
  };

  static const Map<String, String> cableProviders = {
    'dstv': 'DStv',
    'gotv': 'GOtv',
    'startimes': 'StarTimes',
  };

  String get businessTypeLabel => businessTypes[businessType] ?? 'Organization';

  String get locationLabel {
    final parts = [city, state].where((e) => e != null && e.trim().isNotEmpty).cast<String>().toList();
    return parts.join(', ');
  }

  factory OrganizationModel.fromJson(Map<String, dynamic> json) {
    return OrganizationModel(
      id: json['id'].toString(),
      ownerId: json['owner_id'].toString(),
      companyName: (json['company_name'] ?? '').toString(),
      businessType: (json['business_type'] ?? 'company').toString(),
      industry: json['industry']?.toString(),
      rcNumber: json['rc_number']?.toString(),
      tin: json['tin']?.toString(),
      companyEmail: json['company_email']?.toString(),
      companyPhone: json['company_phone']?.toString(),
      address: json['address']?.toString(),
      city: json['city']?.toString(),
      state: json['state']?.toString(),
      staffSize: (json['staff_size'] ?? '1-10').toString(),
      website: json['website']?.toString(),
      contactPersonName: json['contact_person_name']?.toString(),
      monthlyBudgetTarget: (json['monthly_budget_target'] as num?)?.toDouble() ?? 0.0,
      logoUrl: json['logo_url']?.toString(),
      status: (json['status'] ?? 'active').toString(),
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
    );
  }
}
