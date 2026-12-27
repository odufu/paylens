import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/features/company/data/models/organization_model.dart';
import 'package:mspay/features/company/presentation/state/company_provider.dart';

class CompanyProfileTab extends StatefulWidget {
  final OrganizationModel org;
  final bool isDark;

  const CompanyProfileTab({super.key, required this.org, required this.isDark});

  @override
  State<CompanyProfileTab> createState() => _CompanyProfileTabState();
}

class _CompanyProfileTabState extends State<CompanyProfileTab> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _industryCtrl;
  late TextEditingController _rcCtrl;
  late TextEditingController _tinCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _cityCtrl;
  late TextEditingController _websiteCtrl;
  late TextEditingController _contactCtrl;
  late TextEditingController _budgetCtrl;

  late String _businessType;
  late String _staffSize;
  late String _state;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _syncControllers(widget.org);
  }

  void _syncControllers(OrganizationModel o) {
    _nameCtrl = TextEditingController(text: o.companyName);
    _industryCtrl = TextEditingController(text: o.industry ?? '');
    _rcCtrl = TextEditingController(text: o.rcNumber ?? '');
    _tinCtrl = TextEditingController(text: o.tin ?? '');
    _emailCtrl = TextEditingController(text: o.companyEmail ?? '');
    _phoneCtrl = TextEditingController(text: o.companyPhone ?? '');
    _addressCtrl = TextEditingController(text: o.address ?? '');
    _cityCtrl = TextEditingController(text: o.city ?? '');
    _websiteCtrl = TextEditingController(text: o.website ?? '');
    _contactCtrl = TextEditingController(text: o.contactPersonName ?? '');
    _budgetCtrl = TextEditingController(text: o.monthlyBudgetTarget > 0 ? o.monthlyBudgetTarget.toStringAsFixed(0) : '');
    _businessType = OrganizationModel.businessTypes.containsKey(o.businessType) ? o.businessType : 'company';
    _staffSize = OrganizationModel.staffSizeOptions.contains(o.staffSize) ? o.staffSize : '1-10';
    _state = OrganizationModel.nigerianStates.contains(o.state) ? o.state! : 'Lagos';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _industryCtrl.dispose();
    _rcCtrl.dispose();
    _tinCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _websiteCtrl.dispose();
    _contactCtrl.dispose();
    _budgetCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final rawBudget = _budgetCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '');
      await context.read<CompanyProvider>().updateOrganization(
            orgId: widget.org.id,
            companyName: _nameCtrl.text.trim(),
            businessType: _businessType,
            industry: _industryCtrl.text.trim(),
            rcNumber: _rcCtrl.text.trim(),
            tin: _tinCtrl.text.trim(),
            companyEmail: _emailCtrl.text.trim(),
            companyPhone: _phoneCtrl.text.trim(),
            address: _addressCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
            state: _state,
            staffSize: _staffSize,
            website: _websiteCtrl.text.trim(),
            contactPersonName: _contactCtrl.text.trim(),
            monthlyBudgetTarget: double.tryParse(rawBudget) ?? 0.0,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Company profile updated!'), backgroundColor: AppColors.successGreen),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = widget.isDark ? const Color(0xFF161920) : Colors.white;
    final border = widget.isDark ? const Color(0xFF262B36) : Colors.grey.shade200;
    final titleColor = widget.isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;

    InputDecoration dec(String label, IconData icon) => InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, size: 17),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.building2,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppColors.accentLime
                            : AppColors.primaryForest,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Organization Details', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: titleColor)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: AppColors.successGreen.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(99)),
                        child: Text(widget.org.status.toUpperCase(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.successGreen)),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  TextFormField(
                    controller: _nameCtrl,
                    decoration: dec('Company / Organization Name *', LucideIcons.building2),
                    validator: (v) => (v == null || v.trim().length < 2) ? 'Enter a valid name' : null,
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (_, c) {
                      final wide = c.maxWidth >= 520;
                      Widget pair(Widget a, Widget b) => wide
                          ? Row(children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)])
                          : Column(children: [a, const SizedBox(height: 12), b]);

                      return Column(
                        children: [
                          pair(
                            DropdownButtonFormField<String>(
                              initialValue: _businessType,
                              isExpanded: true,
                              decoration: dec('Organization Type', LucideIcons.briefcase),
                              items: OrganizationModel.businessTypes.entries
                                  .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                                  .toList(),
                              onChanged: (v) => setState(() => _businessType = v ?? 'company'),
                            ),
                            TextFormField(controller: _industryCtrl, decoration: dec('Industry / Sector', LucideIcons.layers)),
                          ),
                          const SizedBox(height: 12),
                          pair(
                            TextFormField(controller: _rcCtrl, decoration: dec('CAC / RC Number', LucideIcons.fileBadge)),
                            TextFormField(controller: _tinCtrl, decoration: dec('Tax ID / TIN', LucideIcons.hash)),
                          ),
                          const SizedBox(height: 12),
                          pair(
                            TextFormField(controller: _emailCtrl, decoration: dec('Company Email', LucideIcons.mail)),
                            TextFormField(controller: _phoneCtrl, decoration: dec('Company Phone', LucideIcons.phone)),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(controller: _addressCtrl, decoration: dec('Office Address', LucideIcons.home)),
                          const SizedBox(height: 12),
                          pair(
                            TextFormField(controller: _cityCtrl, decoration: dec('City', LucideIcons.mapPin)),
                            DropdownButtonFormField<String>(
                              initialValue: _state,
                              isExpanded: true,
                              decoration: dec('State', LucideIcons.map),
                              items: OrganizationModel.nigerianStates.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                              onChanged: (v) => setState(() => _state = v ?? 'Lagos'),
                            ),
                          ),
                          const SizedBox(height: 12),
                          pair(
                            DropdownButtonFormField<String>(
                              initialValue: _staffSize,
                              isExpanded: true,
                              decoration: dec('Team Size', LucideIcons.users),
                              items: OrganizationModel.staffSizeOptions.map((s) => DropdownMenuItem(value: s, child: Text('$s people'))).toList(),
                              onChanged: (v) => setState(() => _staffSize = v ?? '1-10'),
                            ),
                            TextFormField(
                              controller: _budgetCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: dec('Monthly Budget Target (₦)', LucideIcons.wallet),
                            ),
                          ),
                          const SizedBox(height: 12),
                          pair(
                            TextFormField(controller: _contactCtrl, decoration: dec('Primary Contact Person', LucideIcons.userCog)),
                            TextFormField(controller: _websiteCtrl, decoration: dec('Website', LucideIcons.globe)),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ElevatedButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accentLime))
                          : const Icon(LucideIcons.save, size: 16),
                      label: const Text('Save Changes', style: TextStyle(fontWeight: FontWeight.w900)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryForest,
                        foregroundColor: AppColors.accentLime,
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
