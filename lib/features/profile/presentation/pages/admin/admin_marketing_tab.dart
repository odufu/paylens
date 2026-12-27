import 'dart:typed_data';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/presentation/widgets/package_picker_sheet.dart';
import 'package:mspay/core/services/pricing_service.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/app_action_router.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';
import 'package:provider/provider.dart';
import 'admin_excel_table.dart';

/// Modern Marketing & Engagement Studio:
/// 1. Personalized Broadcast Announcement Composer (with account variables, actions, pre-fills & campaign log).
/// 2. In-App Banner Slider Manager (direct file upload to Supabase Storage, zero text required, 3.22:1 preview).
class AdminMarketingTab extends StatefulWidget {
  final List<Map<String, dynamic>> registeredUsers;

  const AdminMarketingTab({
    super.key,
    required this.registeredUsers,
  });

  @override
  State<AdminMarketingTab> createState() => _AdminMarketingTabState();
}

class _AdminMarketingTabState extends State<AdminMarketingTab> {
  // Broadcast composer state
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _bodyCtrl = TextEditingController();
  final TextEditingController _actionLabelCtrl = TextEditingController();
  final TextEditingController _airtimeAmtCtrl = TextEditingController();
  final TextEditingController _customPhoneCtrl = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _bodyFocus = FocusNode();

  String _category = 'promos';
  String _audience = 'all';
  String _broadcastLanguage = 'all';
  String? _selectedTestUserId;
  String _actionType = 'none';
  String _prefillProvider = 'MTN';
  Map<String, dynamic>? _prefillDataPackage;
  bool _useRecipientPhone = true;
  bool _isSendingBroadcast = false;
  bool _isLoadingPackages = false;

  // Campaign history
  List<Map<String, dynamic>> _campaigns = [];
  bool _isLoadingCampaigns = false;

  // Banner upload state
  Uint8List? _pickedBannerBytes;
  String? _pickedBannerName;
  String _pickedBannerExt = 'jpg';
  String _bannerActionType = 'none';
  String _bannerLanguage = 'all';
  String _bannerPrefillProvider = 'MTN';
  final TextEditingController _bannerUrlCtrl = TextEditingController();
  final TextEditingController _bannerTitleCtrl = TextEditingController();
  bool _isUploadingBanner = false;
  final Set<String> _busyServiceIcons = {};

  static const List<Map<String, dynamic>> _serviceIconDefs = [
    {'key': 'budgeting', 'label': 'Budgeting', 'icon': LucideIcons.lock, 'color': Color(0xFF10B981)},
    {'key': 'bulk_sub', 'label': 'Bulk Sub', 'icon': LucideIcons.layers, 'color': Color(0xFF14B8A6)},
    {'key': 'airtime', 'label': 'Airtime', 'icon': LucideIcons.smartphone, 'color': Color(0xFF22C55E)},
    {'key': 'data', 'label': 'Data', 'icon': LucideIcons.barChart2, 'color': Color(0xFF4285F4)},
    {'key': 'electricity', 'label': 'Electricity', 'icon': LucideIcons.zap, 'color': Color(0xFFF4B400)},
    {'key': 'cable_tv', 'label': 'Cable TV', 'icon': LucideIcons.tv, 'color': Color(0xFFEF4444)},
    {'key': 'betting', 'label': 'Betting', 'icon': LucideIcons.gamepad2, 'color': Color(0xFFA855F7)},
    {'key': 'academic', 'label': 'Academic', 'icon': LucideIcons.graduationCap, 'color': Color(0xFFF97316)},
  ];

  static const List<Map<String, String>> _variables = [
    {'token': '{{first_name}}', 'label': 'First Name'},
    {'token': '{{full_name}}', 'label': 'Full Name'},
    {'token': '{{phone}}', 'label': 'Phone'},
    {'token': '{{wallet_balance}}', 'label': 'Wallet Balance'},
    {'token': '{{cashback_balance}}', 'label': 'Cashback'},
    {'token': '{{kyc_tier}}', 'label': 'Tier (1/2)'},
    {'token': '{{account_status}}', 'label': 'Verified Status'},
  ];

  static const List<String> _dataNetworks = ['MTN', 'Airtel', 'Glo', '9mobile', 'Smile'];
  static const List<String> _airtimeNetworks = ['MTN', 'Airtel', 'Glo', '9mobile'];

  @override
  void initState() {
    super.initState();
    _titleCtrl.addListener(_onTextChanged);
    _bodyCtrl.addListener(_onTextChanged);
    _actionLabelCtrl.addListener(_onTextChanged);
    _loadCampaigns();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _actionLabelCtrl.dispose();
    _airtimeAmtCtrl.dispose();
    _customPhoneCtrl.dispose();
    _titleFocus.dispose();
    _bodyFocus.dispose();
    _bannerUrlCtrl.dispose();
    _bannerTitleCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCampaigns() async {
    setState(() => _isLoadingCampaigns = true);
    try {
      final res = await SupabaseService.client
          .from('marketing_campaigns')
          .select('*')
          .order('created_at', ascending: false)
          .limit(20);
      if (mounted) {
        setState(() => _campaigns = List<Map<String, dynamic>>.from(res));
      }
    } catch (e) {
      debugPrint('Failed to load marketing campaigns: $e');
    } finally {
      if (mounted) setState(() => _isLoadingCampaigns = false);
    }
  }

  void _insertVariable(String token) {
    final targetCtrl = _titleFocus.hasFocus ? _titleCtrl : _bodyCtrl;
    final text = targetCtrl.text;
    final sel = targetCtrl.selection;
    final start = sel.start >= 0 ? sel.start : text.length;
    final end = sel.end >= 0 ? sel.end : text.length;
    final updated = text.replaceRange(start, end, token);
    targetCtrl.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    if (_titleFocus.hasFocus) {
      _titleFocus.requestFocus();
    } else {
      _bodyFocus.requestFocus();
    }
  }

  Map<String, dynamic>? get _previewUser {
    if (widget.registeredUsers.isEmpty) return null;
    if (_audience == 'selected' && _selectedTestUserId != null) {
      final match = widget.registeredUsers
          .where((u) => u['id']?.toString() == _selectedTestUserId)
          .firstOrNull;
      if (match != null) return match;
    }
    return widget.registeredUsers.first;
  }

  String _renderPreview(String template) {
    final u = _previewUser;
    final fullName = (u?['full_name'] ?? 'Joel Odufu').toString().trim();
    final safeFull = fullName.isNotEmpty ? fullName : 'PayLenze User';
    final firstName = safeFull.split(' ').first;
    String phone = (u?['phone'] ?? '08085040146').toString().trim();
    if (phone.startsWith('+234') && phone.length == 14) {
      phone = '0${phone.substring(4)}';
    }
    final bal = ((u?['wallet_balance'] as num?)?.toDouble() ?? 1500.0).toStringAsFixed(2);
    final cb = ((u?['cashback_balance'] as num?)?.toDouble() ?? 25.0).toStringAsFixed(2);
    final verified = u?['kyc_verified'] == true;

    return template
        .replaceAll('{{first_name}}', firstName)
        .replaceAll('{{full_name}}', safeFull)
        .replaceAll('{{phone}}', phone)
        .replaceAll('{{wallet_balance}}', '₦$bal')
        .replaceAll('{{cashback_balance}}', '₦$cb')
        .replaceAll('{{kyc_tier}}', verified ? 'Tier 2' : 'Tier 1')
        .replaceAll('{{account_status}}', verified ? 'Verified' : 'Unverified');
  }

  Future<void> _pickPrefillDataPackage() async {
    setState(() => _isLoadingPackages = true);
    try {
      final isSmile = _prefillProvider.toLowerCase() == 'smile';
      final svcType = isSmile ? 'Smile' : 'Data';
      final svcId = isSmile ? 'smile-direct' : _prefillProvider.toLowerCase();

      final res = await SupabaseService.client
          .from('provider_packages_cache')
          .select('package_code, package_name, base_amount, data_type')
          .eq('is_available', true)
          .eq('service_type', svcType)
          .ilike('service_id', '%$svcId%')
          .order('base_amount', ascending: true)
          .limit(300);

      final rows = List<Map<String, dynamic>>.from(res);
      if (rows.isEmpty) {
        if (mounted) _showSnack('No cached data packages found for $_prefillProvider.', isError: true);
        return;
      }

      final mapped = rows.map((r) {
        final base = (r['base_amount'] as num?)?.toDouble() ?? 0.0;
        final resolved = PricingService.resolve(
          basePrice: base,
          serviceType: svcType,
          serviceId: svcId,
          packageCode: (r['package_code'] ?? '*').toString(),
        );
        return {
          'name': (r['package_name'] ?? '').toString(),
          'code': (r['package_code'] ?? '').toString(),
          'base_amount': base,
          'amount': resolved.finalPrice,
          'cashback_amount': resolved.cashbackAmount,
          'data_type': (r['data_type'] ?? '').toString(),
        };
      }).toList();

      if (!mounted) return;
      final picked = await PackagePickerSheet.show(
        context,
        title: 'Pre-fill $_prefillProvider Data Plan',
        packages: mapped,
        selectedCode: _prefillDataPackage?['code']?.toString(),
      );
      if (picked != null && mounted) {
        setState(() {
          _prefillDataPackage = picked;
          if (_actionLabelCtrl.text.trim().isEmpty ||
              _actionLabelCtrl.text.startsWith('Buy ')) {
            _actionLabelCtrl.text = 'Buy $_prefillProvider Data';
          }
        });
      }
    } catch (e) {
      if (mounted) _showSnack('Could not load data packages: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isLoadingPackages = false);
    }
  }

  Map<String, dynamic> _buildBroadcastActionPayload() {
    final payload = <String, dynamic>{};
    if (_actionType == 'data') {
      payload['provider'] = _prefillProvider;
      if (_prefillDataPackage != null) {
        payload['package_code'] = _prefillDataPackage!['code'];
        payload['package_name'] = _prefillDataPackage!['name'];
        payload['amount'] = _prefillDataPackage!['amount'];
      }
      if (_useRecipientPhone) {
        payload['use_recipient_phone'] = true;
      } else if (_customPhoneCtrl.text.trim().isNotEmpty) {
        payload['phone'] = _customPhoneCtrl.text.trim();
      }
    } else if (_actionType == 'airtime') {
      payload['provider'] = _prefillProvider;
      final amt = double.tryParse(_airtimeAmtCtrl.text.replaceAll(',', '').trim());
      if (amt != null && amt > 0) payload['amount'] = amt;
      if (_useRecipientPhone) {
        payload['use_recipient_phone'] = true;
      } else if (_customPhoneCtrl.text.trim().isNotEmpty) {
        payload['phone'] = _customPhoneCtrl.text.trim();
      }
    }
    return payload;
  }

  Future<void> _sendBroadcast() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.isEmpty || body.isEmpty) {
      _showSnack('Please enter both announcement title and message body.', isError: true);
      return;
    }
    if (_audience == 'selected' && (_selectedTestUserId == null || _selectedTestUserId!.isEmpty)) {
      _showSnack('Please choose a target user for single-user test.', isError: true);
      return;
    }

    setState(() => _isSendingBroadcast = true);
    try {
      final res = await SupabaseService.client.functions.invoke(
        'send-broadcast',
        body: {
          'title_template': title,
          'body_template': body,
          'category': _category,
          'audience': _audience,
          'target_language': _broadcastLanguage,
          'target_profile_ids': _audience == 'selected' ? [_selectedTestUserId] : null,
          'action_type': _actionType == 'none' ? null : _actionType,
          'action_label': _actionType == 'none'
              ? null
              : (_actionLabelCtrl.text.trim().isEmpty
                  ? AppActionRouter.optionFor(_actionType).defaultCta
                  : _actionLabelCtrl.text.trim()),
          'action_payload': _buildBroadcastActionPayload(),
        },
      );

      if (res.status < 200 || res.status >= 300) {
        final err = res.data is Map ? (res.data['error'] ?? 'Failed to send') : 'Failed to send';
        throw Exception(err);
      }

      final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : {};
      final count = data['recipient_count'] ?? 0;
      final pushConfigured = data['push_configured'] == true;
      final pushSent = data['push_sent_count'] ?? 0;

      _titleCtrl.clear();
      _bodyCtrl.clear();
      _actionLabelCtrl.clear();
      _airtimeAmtCtrl.clear();
      _customPhoneCtrl.clear();
      setState(() {
        _prefillDataPackage = null;
        _actionType = 'none';
      });
      await _loadCampaigns();

      _showSnack(
        pushConfigured
            ? 'Sent to $count user(s) in-app & $pushSent push notification(s)!'
            : 'Delivered to $count user(s) in Notifications tab (live toast when open). Add OneSignal keys to also push to closed phones.',
      );
    } catch (e) {
      _showSnack('Broadcast failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSendingBroadcast = false);
    }
  }

  Future<void> _pickBannerFile() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.image,
        withData: true,
        allowMultiple: false,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.first;
      if (f.bytes == null || f.bytes!.isEmpty) {
        _showSnack('Could not read file bytes. Please try another image.', isError: true);
        return;
      }
      if (f.bytes!.lengthInBytes > 5 * 1024 * 1024) {
        _showSnack('Banner image must be smaller than 5 MB.', isError: true);
        return;
      }
      final ext = (f.extension ?? 'jpg').toLowerCase();
      setState(() {
        _pickedBannerBytes = f.bytes;
        _pickedBannerName = f.name;
        _pickedBannerExt = ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
      });
    } catch (e) {
      _showSnack('File picker error: $e', isError: true);
    }
  }

  Future<void> _publishBanner(WalletProvider wp) async {
    final hasFile = _pickedBannerBytes != null;
    final manualUrl = _bannerUrlCtrl.text.trim();
    if (!hasFile && manualUrl.isEmpty) {
      _showSnack('Please upload a banner image (no text required!).', isError: true);
      return;
    }

    setState(() => _isUploadingBanner = true);
    try {
      String imageUrl = manualUrl;
      if (hasFile) {
        final uploaded = await wp.uploadMarketingBannerImage(_pickedBannerBytes!, _pickedBannerExt);
        if (uploaded == null || uploaded.isEmpty) {
          throw Exception('Storage upload failed. Ensure you are signed in as admin.');
        }
        imageUrl = uploaded;
      }

      final opt = AppActionRouter.optionFor(_bannerActionType);
      final payload = <String, dynamic>{};
      if (_bannerActionType == 'data' || _bannerActionType == 'airtime') {
        payload['provider'] = _bannerPrefillProvider;
      }

      final ok = await wp.addMarketingBanner(
        imageUrl,
        _bannerTitleCtrl.text.trim(),
        opt.defaultPath,
        actionType: _bannerActionType == 'none' ? null : _bannerActionType,
        actionPayload: payload,
        targetLanguage: _bannerLanguage,
      );

      if (!ok) {
        throw Exception('Failed to save banner slide.');
      }

      if (mounted) {
        setState(() {
          _pickedBannerBytes = null;
          _pickedBannerName = null;
          _bannerUrlCtrl.clear();
          _bannerTitleCtrl.clear();
          _bannerActionType = 'none';
        });
        _showSnack('Banner slide uploaded & live on Home carousel!');
      }
    } catch (e) {
      _showSnack('Banner upload failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isUploadingBanner = false);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.errorRed : AppColors.successGreen,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _uploadServiceIcon(WalletProvider wp, String serviceKey, String label) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['gif', 'png', 'jpg', 'jpeg', 'webp'],
        withData: true,
        allowMultiple: false,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.first;
      if (f.bytes == null || f.bytes!.isEmpty) {
        _showSnack('Could not read file bytes. Try another GIF or image.', isError: true);
        return;
      }
      if (f.bytes!.lengthInBytes > 5 * 1024 * 1024) {
        _showSnack('Icon file must be 5 MB or smaller.', isError: true);
        return;
      }
      final ext = (f.extension ?? 'gif').toLowerCase();
      setState(() => _busyServiceIcons.add(serviceKey));
      final url = await wp.uploadServiceIconImage(serviceKey, f.bytes!, ext);
      if (url == null || url.isEmpty) {
        throw Exception('Upload failed. Ensure you are signed in as admin.');
      }
      final ok = await wp.updateServiceIcon(serviceKey, url);
      if (!ok) {
        throw Exception('Uploaded file but failed to update icon config.');
      }
      _showSnack('$label icon updated! Live on Home immediately.');
    } catch (e) {
      _showSnack('Service icon upload failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busyServiceIcons.remove(serviceKey));
    }
  }

  Future<void> _promptServiceIconUrl(
    BuildContext context,
    WalletProvider wp,
    AdminTablePalette p,
    String serviceKey,
    String label,
    String? currentUrl,
  ) async {
    final ctrl = TextEditingController(text: currentUrl ?? '');
    final saved = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text('$label Icon URL', style: TextStyle(color: p.titleColor, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          style: TextStyle(color: p.titleColor, fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'Animated GIF / PNG / WebP URL',
            hintText: 'https://.../icon.gif (leave blank for default)',
            isDense: true,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryForest,
              foregroundColor: AppColors.accentLime,
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    setState(() => _busyServiceIcons.add(serviceKey));
    try {
      final ok = await wp.updateServiceIcon(serviceKey, saved.isEmpty ? null : saved);
      if (ok) {
        _showSnack(saved.isEmpty ? '$label reset to default icon.' : '$label icon URL saved!');
      } else {
        _showSnack('Failed to update $label icon.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busyServiceIcons.remove(serviceKey));
    }
  }

  Widget _buildServiceIconsManager(AdminTablePalette p) {
    return Consumer<WalletProvider>(
      builder: (context, wp, _) {
        return _card(
          p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionHeader(
                p,
                LucideIcons.sparkles,
                'Home Service Icons (Animated GIFs)',
                'Upload an animated GIF/image per Home service icon, or leave default to keep the original Lucide design',
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, box) {
                  final cols = box.maxWidth >= 900 ? 4 : (box.maxWidth >= 560 ? 2 : 1);
                  const gap = 12.0;
                  final itemWidth = (box.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: _serviceIconDefs.map((def) {
                      final key = def['key'] as String;
                      final label = def['label'] as String;
                      final icon = def['icon'] as IconData;
                      final color = def['color'] as Color;
                      final url = wp.serviceIconUrl(key);
                      final hasCustom = url != null;
                      final isBusy = _busyServiceIcons.contains(key);

                      return SizedBox(
                        width: itemWidth,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: p.headerBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: hasCustom
                                  ? AppColors.primaryForest.withValues(alpha: 0.7)
                                  : p.gridColor,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: color.withValues(alpha: p.isDark ? 0.12 : 0.08),
                                      border: Border.all(color: color, width: 1.6),
                                    ),
                                    child: hasCustom
                                        ? ClipOval(
                                            child: Image.network(
                                              url,
                                              width: 49,
                                              height: 49,
                                              fit: BoxFit.cover,
                                              gaplessPlayback: true,
                                              errorBuilder: (_, _, _) =>
                                                  Center(child: Icon(icon, color: color, size: 22)),
                                            ),
                                          )
                                        : Center(child: Icon(icon, color: color, size: 22)),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          label,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: p.titleColor,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        adminExcelPill(
                                          hasCustom ? 'CUSTOM GIF' : 'DEFAULT',
                                          hasCustom ? p.amberMuted : p.blueMuted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: isBusy
                                          ? null
                                          : () => _uploadServiceIcon(wp, key, label),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.primaryForest,
                                        foregroundColor: AppColors.accentLime,
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                                      ),
                                      icon: isBusy
                                          ? const SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: AppColors.accentLime,
                                              ),
                                            )
                                          : const Icon(LucideIcons.upload, size: 13),
                                      label: const Text('Upload GIF'),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    tooltip: 'Paste GIF/Image URL',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: isBusy
                                        ? null
                                        : () => _promptServiceIconUrl(context, wp, p, key, label, url),
                                    icon: Icon(LucideIcons.link, size: 16, color: p.mutedColor),
                                  ),
                                  if (hasCustom)
                                    IconButton(
                                      tooltip: 'Reset to default icon',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: isBusy
                                          ? null
                                          : () async {
                                              setState(() => _busyServiceIcons.add(key));
                                              try {
                                                final ok = await wp.updateServiceIcon(key, null);
                                                if (ok) {
                                                  _showSnack('$label reset to default icon.');
                                                }
                                              } finally {
                                                if (mounted) {
                                                  setState(() => _busyServiceIcons.remove(key));
                                                }
                                              }
                                            },
                                      icon: const Icon(LucideIcons.rotateCcw, size: 16, color: AppColors.errorRed),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    return Container(
      color: p.bg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 1060;
          final broadcastCol = _buildBroadcastStudio(p);
          final bannerCol = _buildBannerManager(p);
          final serviceIconsCard = _buildServiceIconsManager(p);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: broadcastCol),
                      const SizedBox(width: 16),
                      Expanded(flex: 5, child: bannerCol),
                    ],
                  )
                else ...[
                  broadcastCol,
                  const SizedBox(height: 16),
                  bannerCol,
                ],
                const SizedBox(height: 16),
                serviceIconsCard,
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _card(AdminTablePalette p, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.gridColor),
      ),
      child: child,
    );
  }

  Widget _sectionHeader(AdminTablePalette p, IconData icon, String title, String subtitle) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.primaryForest.withValues(alpha: p.isDark ? 0.35 : 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 18, color: p.isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: p.titleColor)),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(fontSize: 11.5, color: p.mutedColor)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBroadcastStudio(AdminTablePalette p) {
    final actionOpt = AppActionRouter.optionFor(_actionType);
    final previewTitle = _titleCtrl.text.trim().isEmpty
        ? 'Hey {{first_name}}, earn up to 2% cashback today!'
        : _titleCtrl.text.trim();
    final previewBody = _bodyCtrl.text.trim().isEmpty
        ? 'Your wallet balance is {{wallet_balance}} ({{kyc_tier}}). Tap below to recharge fast.'
        : _bodyCtrl.text.trim();
    final previewCta = _actionType == 'none'
        ? ''
        : (_actionLabelCtrl.text.trim().isEmpty ? actionOpt.defaultCta : _actionLabelCtrl.text.trim());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionHeader(
                p,
                LucideIcons.megaphone,
                'Personalized Broadcast Studio',
                'Send live notifications with account variables & pre-filled in-app actions',
              ),
              const SizedBox(height: 12),
              // Push channel transparency note
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.blueMuted.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.blueMuted.withValues(alpha: 0.25)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(LucideIcons.bellRing, size: 15, color: p.blueMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'In-app Notifications tab + instant live top banner work right now. Add OneSignal keys to Supabase secrets to also pop up on closed phones.',
                        style: TextStyle(fontSize: 11.5, color: p.titleColor, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Audience & Category row
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      initialValue: _audience,
                      isExpanded: true,
                      dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Audience',
                        isDense: true,
                        filled: true,
                        fillColor: p.inputFill,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All Users')),
                        DropdownMenuItem(value: 'tier1', child: Text('Tier 1 (Unverified)')),
                        DropdownMenuItem(value: 'tier2', child: Text('Tier 2 (BVN Verified)')),
                        DropdownMenuItem(value: 'funded', child: Text('Funded Wallets (> ₦0)')),
                        DropdownMenuItem(value: 'unfunded', child: Text('Unfunded Wallets (₦0)')),
                        DropdownMenuItem(value: 'has_cashback', child: Text('Has Cashback (> ₦0)')),
                        DropdownMenuItem(value: 'selected', child: Text('Single Test User')),
                      ],
                      onChanged: (v) => setState(() => _audience = v ?? 'all'),
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      initialValue: _broadcastLanguage,
                      isExpanded: true,
                      dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Target Language',
                        isDense: true,
                        filled: true,
                        fillColor: p.inputFill,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All Languages')),
                        DropdownMenuItem(value: 'en', child: Text('English (EN)')),
                        DropdownMenuItem(value: 'ha', child: Text('Hausa (HA)')),
                        DropdownMenuItem(value: 'ig', child: Text('Igbo (IG)')),
                        DropdownMenuItem(value: 'yo', child: Text('Yorùbá (YO)')),
                      ],
                      onChanged: (v) => setState(() => _broadcastLanguage = v ?? 'all'),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final cat in ['promos', 'alerts', 'transactions'])
                        ChoiceChip(
                          label: Text(cat[0].toUpperCase() + cat.substring(1), style: const TextStyle(fontSize: 12)),
                          selected: _category == cat,
                          selectedColor: AppColors.primaryForest,
                          labelStyle: TextStyle(
                            color: _category == cat ? Colors.white : p.titleColor,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) => setState(() => _category = cat),
                        ),
                    ],
                  ),
                ],
              ),

              if (_audience == 'selected') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _selectedTestUserId,
                  isExpanded: true,
                  dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
                  decoration: InputDecoration(
                    labelText: 'Choose Test Recipient',
                    isDense: true,
                    filled: true,
                    fillColor: p.inputFill,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: widget.registeredUsers.map((u) {
                    final name = (u['full_name'] ?? 'User').toString();
                    final phone = (u['phone'] ?? '').toString();
                    return DropdownMenuItem(
                      value: u['id'].toString(),
                      child: Text('$name ($phone)', overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (v) => setState(() => _selectedTestUserId = v),
                ),
              ],

              const SizedBox(height: 14),

              // Account Variable chips
              Text(
                'Tap to insert account variables:',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.mutedColor),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _variables.map((v) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _insertVariable(v['token']!),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: p.headerBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.gridColor),
                      ),
                      child: Text(
                        '${v['label']} ${v['token']}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: p.isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _titleCtrl,
                focusNode: _titleFocus,
                decoration: InputDecoration(
                  labelText: 'Notification Title',
                  hintText: 'e.g. Hey {{first_name}}, earn up to 2% cashback!',
                  filled: true,
                  fillColor: p.inputFill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _bodyCtrl,
                focusNode: _bodyFocus,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Personalized Message Body',
                  hintText: 'e.g. You have {{wallet_balance}} ready in your {{kyc_tier}} wallet...',
                  filled: true,
                  fillColor: p.inputFill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 14),

              // Action & Pre-fill builder
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.headerBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.gridColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.mousePointerClick, size: 15, color: p.titleColor),
                        const SizedBox(width: 7),
                        Text(
                          'Tap Action & Pre-Filled Service',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.titleColor),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _actionType,
                      isExpanded: true,
                      dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Open Screen When Tapped',
                        isDense: true,
                        filled: true,
                        fillColor: p.inputFill,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      items: AppActionRouter.options
                          .map((o) => DropdownMenuItem(
                                value: o.type,
                                child: Row(
                                  children: [
                                    Icon(o.icon, size: 15, color: p.mutedColor),
                                    const SizedBox(width: 8),
                                    Flexible(child: Text(o.label, overflow: TextOverflow.ellipsis)),
                                  ],
                                ),
                              ))
                          .toList(),
                      onChanged: (v) {
                        final next = v ?? 'none';
                        setState(() {
                          _actionType = next;
                          _prefillDataPackage = null;
                          if (next != 'none') {
                            _actionLabelCtrl.text = AppActionRouter.optionFor(next).defaultCta;
                          } else {
                            _actionLabelCtrl.clear();
                          }
                        });
                      },
                    ),
                    if (_actionType != 'none') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _actionLabelCtrl,
                        decoration: InputDecoration(
                          labelText: 'CTA Button Label',
                          isDense: true,
                          filled: true,
                          fillColor: p.inputFill,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ],
                    if (_actionType == 'data' || _actionType == 'airtime') ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 150,
                            child: DropdownButtonFormField<String>(
                              initialValue: (_actionType == 'data' ? _dataNetworks : _airtimeNetworks)
                                      .contains(_prefillProvider)
                                  ? _prefillProvider
                                  : 'MTN',
                              isExpanded: true,
                              dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
                              decoration: InputDecoration(
                                labelText: 'Network',
                                isDense: true,
                                filled: true,
                                fillColor: p.inputFill,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              items: (_actionType == 'data' ? _dataNetworks : _airtimeNetworks)
                                  .map((n) => DropdownMenuItem(value: n, child: Text(n)))
                                  .toList(),
                              onChanged: (v) => setState(() {
                                _prefillProvider = v ?? 'MTN';
                                _prefillDataPackage = null;
                              }),
                            ),
                          ),
                          if (_actionType == 'data')
                            OutlinedButton.icon(
                              onPressed: _isLoadingPackages ? null : _pickPrefillDataPackage,
                              icon: _isLoadingPackages
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(LucideIcons.packageSearch, size: 15),
                              label: Text(
                                _prefillDataPackage == null
                                    ? 'Pre-fill Data Plan (Optional)'
                                    : '${_prefillDataPackage!['name']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            )
                          else
                            SizedBox(
                              width: 165,
                              child: TextField(
                                controller: _airtimeAmtCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: 'Pre-fill Amount (₦)',
                                  isDense: true,
                                  filled: true,
                                  fillColor: p.inputFill,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          'Pre-fill each recipient\'s own phone number',
                          style: TextStyle(fontSize: 12.5, color: p.titleColor),
                        ),
                        value: _useRecipientPhone,
                        activeTrackColor: AppColors.primaryForest,
                        onChanged: (v) => setState(() => _useRecipientPhone = v),
                      ),
                      if (!_useRecipientPhone)
                        TextField(
                          controller: _customPhoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: 'Fixed Phone Number (Optional)',
                            isDense: true,
                            filled: true,
                            fillColor: p.inputFill,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Live personalized preview
              Text(
                'Live Preview (sample account):',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.mutedColor),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.isDark ? const Color(0xFF0E1419) : const Color(0xFFF6F9F7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.gridColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppColors.primaryForest.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _category == 'alerts'
                                ? LucideIcons.shieldAlert
                                : (_category == 'transactions' ? LucideIcons.wallet : LucideIcons.sparkles),
                            size: 14,
                            color: p.isDark ? AppColors.accentLime : AppColors.primaryForest,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _category.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: p.mutedColor,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _renderPreview(previewTitle),
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: p.titleColor),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _renderPreview(previewBody),
                      style: TextStyle(fontSize: 12, color: p.mutedColor, height: 1.35),
                    ),
                    if (previewCta.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.primaryForest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(actionOpt.icon, size: 12.5, color: AppColors.accentLime),
                            const SizedBox(width: 6),
                            Text(
                              previewCta,
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                            const SizedBox(width: 4),
                            const Icon(LucideIcons.arrowRight, size: 12, color: Colors.white),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              SizedBox(
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: _isSendingBroadcast ? null : _sendBroadcast,
                  icon: _isSendingBroadcast
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.send, size: 16),
                  label: Text(_isSendingBroadcast ? 'Broadcasting...' : 'Broadcast Announcement'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Recent campaigns log
        _card(
          p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Recent Campaigns', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: p.titleColor)),
                  IconButton(
                    icon: Icon(LucideIcons.refreshCw, size: 15, color: p.mutedColor),
                    onPressed: _loadCampaigns,
                    tooltip: 'Refresh campaigns',
                  ),
                ],
              ),
              if (_isLoadingCampaigns)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else if (_campaigns.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No broadcasts sent yet.',
                    style: TextStyle(fontSize: 12, color: p.mutedColor),
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _campaigns.length,
                  separatorBuilder: (_, _) => Divider(height: 14, color: p.gridColor),
                  itemBuilder: (_, i) {
                    final c = _campaigns[i];
                    final rawPayload = c['action_payload'];
                    final desc = AppActionRouter.describeAction(
                      actionType: c['action_type']?.toString(),
                      actionPayload: rawPayload is Map ? Map<String, dynamic>.from(rawPayload) : null,
                    );
                    final dt = DateTime.tryParse((c['created_at'] ?? '').toString())?.toLocal();
                    final when = dt == null
                        ? ''
                        : '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                (c['title_template'] ?? '').toString(),
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.titleColor),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(when, style: TextStyle(fontSize: 10.5, color: p.mutedColor)),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            adminExcelPill('${c['recipient_count'] ?? 0} sent', p.emerald),
                            adminExcelPill((c['audience'] ?? 'all').toString().toUpperCase(), p.blueMuted),
                            adminExcelPill('LANG: ${(c['target_language'] ?? 'all').toString().toUpperCase()}', p.amberMuted),
                            adminExcelPill(desc, p.mutedColor),
                            if (c['push_configured'] == true)
                              adminExcelPill('OS Push: ${c['push_sent_count'] ?? 0}', p.purpleMuted),
                          ],
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBannerManager(AdminTablePalette p) {
    return Consumer<WalletProvider>(
      builder: (context, wp, _) {
        final banners = wp.marketingBanners;
        return _card(
          p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionHeader(
                p,
                LucideIcons.image,
                'In-App Banner Slider',
                'Upload 1288×400 (3.22:1) banner images — no headline or URL text needed',
              ),
              const SizedBox(height: 14),

              // Direct Upload Box
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _isUploadingBanner ? null : _pickBannerFile,
                child: AspectRatio(
                  aspectRatio: 3.22,
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.inputFill,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _pickedBannerBytes != null ? AppColors.primaryForest : p.gridColor,
                        width: _pickedBannerBytes != null ? 1.5 : 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _pickedBannerBytes != null
                        ? Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.memory(_pickedBannerBytes!, fit: BoxFit.cover),
                              Positioned(
                                right: 10,
                                bottom: 10,
                                child: Container(
                                  width: 18,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: AppColors.accentLime,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.6),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    _pickedBannerName ?? 'Selected',
                                    style: const TextStyle(fontSize: 10, color: Colors.white),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(LucideIcons.uploadCloud, size: 26, color: p.isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest),
                              const SizedBox(height: 6),
                              Text(
                                'Click to upload banner image (JPG / PNG / WebP)',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.titleColor),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Recommended: 1288×400 (3.22:1) • Max 5 MB',
                                style: TextStyle(fontSize: 11, color: p.mutedColor),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Tap Action selector
              DropdownButtonFormField<String>(
                initialValue: _bannerActionType,
                isExpanded: true,
                dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
                decoration: InputDecoration(
                  labelText: 'Tap Action (Where Banner Opens)',
                  isDense: true,
                  filled: true,
                  fillColor: p.inputFill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: AppActionRouter.options
                    .map((o) => DropdownMenuItem(
                          value: o.type,
                          child: Row(
                            children: [
                              Icon(o.icon, size: 15, color: p.mutedColor),
                              const SizedBox(width: 8),
                              Flexible(child: Text(o.label, overflow: TextOverflow.ellipsis)),
                            ],
                          ),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _bannerActionType = v ?? 'none'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _bannerLanguage,
                isExpanded: true,
                dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
                decoration: InputDecoration(
                  labelText: 'Show to Language',
                  isDense: true,
                  filled: true,
                  fillColor: p.inputFill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All Languages (Everyone)')),
                  DropdownMenuItem(value: 'en', child: Text('English Only (EN)')),
                  DropdownMenuItem(value: 'ha', child: Text('Hausa Only (HA)')),
                  DropdownMenuItem(value: 'ig', child: Text('Igbo Only (IG)')),
                  DropdownMenuItem(value: 'yo', child: Text('Yorùbá Only (YO)')),
                ],
                onChanged: (v) => setState(() => _bannerLanguage = v ?? 'all'),
              ),
              if (_bannerActionType == 'data' || _bannerActionType == 'airtime') ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: (_bannerActionType == 'data' ? _dataNetworks : _airtimeNetworks)
                          .contains(_bannerPrefillProvider)
                      ? _bannerPrefillProvider
                      : 'MTN',
                  isExpanded: true,
                  dropdownColor: p.isDark ? const Color(0xFF1C2029) : Colors.white,
                  decoration: InputDecoration(
                    labelText: 'Default Network',
                    isDense: true,
                    filled: true,
                    fillColor: p.inputFill,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: (_bannerActionType == 'data' ? _dataNetworks : _airtimeNetworks)
                      .map((n) => DropdownMenuItem(value: n, child: Text(n)))
                      .toList(),
                  onChanged: (v) => setState(() => _bannerPrefillProvider = v ?? 'MTN'),
                ),
              ],

              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Optional: External image URL or internal label',
                  style: TextStyle(fontSize: 12, color: p.mutedColor),
                ),
                children: [
                  TextField(
                    controller: _bannerTitleCtrl,
                    decoration: InputDecoration(
                      labelText: 'Internal Label (Optional)',
                      isDense: true,
                      filled: true,
                      fillColor: p.inputFill,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _bannerUrlCtrl,
                    decoration: InputDecoration(
                      labelText: 'Or Paste Image URL (Optional)',
                      isDense: true,
                      filled: true,
                      fillColor: p.inputFill,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: ElevatedButton.icon(
                  onPressed: _isUploadingBanner ? null : () => _publishBanner(wp),
                  icon: _isUploadingBanner
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.upload, size: 16),
                  label: Text(_isUploadingBanner ? 'Uploading...' : 'Publish Banner Slide'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),

              const Divider(height: 28),
              Text(
                'Live Slides (${banners.length})',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: p.titleColor),
              ),
              const SizedBox(height: 10),
              if (banners.isEmpty)
                Text(
                  'No live banners yet. Upload one above!',
                  style: TextStyle(fontSize: 12, color: p.mutedColor),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: banners.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final banner = banners[i];
                    final isDefault = banner['id'].toString().startsWith('default-');
                    final rawPayload = banner['action_payload'];
                    final actionLabel = AppActionRouter.describeAction(
                      actionType: banner['action_type']?.toString(),
                      actionUrl: banner['action_url']?.toString(),
                      actionPayload: rawPayload is Map ? Map<String, dynamic>.from(rawPayload) : null,
                    );
                    final label = (banner['title'] ?? '').toString().trim();

                    return Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: p.headerBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.gridColor),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: CachedNetworkImage(
                              imageUrl: (banner['image_url'] ?? '').toString(),
                              width: 116,
                              height: 36,
                              fit: BoxFit.cover,
                              placeholder: (_, _) => Container(width: 116, height: 36, color: p.inputFill),
                              errorWidget: (_, _, _) => Container(
                                width: 116,
                                height: 36,
                                color: p.inputFill,
                                alignment: Alignment.center,
                                child: Icon(LucideIcons.image, size: 16, color: p.mutedColor),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (label.isNotEmpty)
                                  Text(
                                    label,
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.titleColor),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                Text(
                                  'Tap → $actionLabel',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.mutedColor,
                                    fontWeight: label.isEmpty ? FontWeight.w600 : FontWeight.w400,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                adminExcelPill(
                                  'LANG: ${(banner['target_language'] ?? 'all').toString().toUpperCase()}',
                                  (banner['target_language'] ?? 'all').toString().toLowerCase() == 'all'
                                      ? p.blueMuted
                                      : p.amberMuted,
                                ),
                              ],
                            ),
                          ),
                          if (!isDefault)
                            IconButton(
                              icon: const Icon(LucideIcons.trash2, color: AppColors.errorRed, size: 17),
                              tooltip: 'Delete slide',
                              onPressed: () async {
                                final ok = await wp.deleteMarketingBanner(banner['id'].toString());
                                if (ok && mounted) {
                                  _showSnack('Banner slide removed.');
                                }
                              },
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}
