import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:provider/provider.dart';
import 'package:mspay/features/wallet/presentation/state/wallet_provider.dart';

/// Marketing Tab — system announcements and marketing banner manager.
class AdminMarketingTab extends StatelessWidget {
  final TextEditingController announcementTitleController;
  final TextEditingController announcementBodyController;
  final TextEditingController bannerImageUrlController;
  final TextEditingController bannerTitleController;
  final TextEditingController bannerActionUrlController;
  final bool isPublishing;
  final bool isSavingBanner;
  final VoidCallback onPublishAnnouncement;
  final Future<void> Function() onAddBanner;

  const AdminMarketingTab({
    super.key,
    required this.announcementTitleController,
    required this.announcementBodyController,
    required this.bannerImageUrlController,
    required this.bannerTitleController,
    required this.bannerActionUrlController,
    required this.isPublishing,
    required this.isSavingBanner,
    required this.onPublishAnnouncement,
    required this.onAddBanner,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Announcement Composer
          Row(
            children: [
              const Icon(LucideIcons.megaphone, color: AppColors.primaryForest, size: 20),
              const SizedBox(width: 8),
              Text(
                'System Announcement Composer',
                style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppColors.textDark),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Compose message to broadcast system-wide to all user terminals:', style: TextStyle(color: AppColors.textGrey, fontSize: 12)),
                const SizedBox(height: 14),
                TextField(
                  controller: announcementTitleController,
                  decoration: InputDecoration(
                    labelText: 'Announcement Title',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: announcementBodyController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Compose Body text...',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: isPublishing ? null : onPublishAnnouncement,
                    icon: isPublishing
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Icon(LucideIcons.send, size: 16),
                    label: const Text('Broadcast Announcement'),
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

          const SizedBox(height: 24),

          // Marketing Banners Manager
          Row(
            children: [
              const Icon(LucideIcons.image, color: AppColors.primaryForest, size: 20),
              const SizedBox(width: 8),
              Text(
                'Marketing Banners Slider Manager',
                style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppColors.textDark),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100),
            ),
            child: Consumer<WalletProvider>(
              builder: (context, walletProvider, _) {
                final banners = walletProvider.marketingBanners;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Current Slides List:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 10),
                    if (banners.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12.0),
                        child: Text(
                          'No custom banners added yet. App will fallback to beautiful system default slides.',
                          style: TextStyle(color: AppColors.textGrey, fontSize: 11, fontStyle: FontStyle.italic),
                        ),
                      )
                    else
                      ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: banners.length,
                        itemBuilder: (context, index) {
                          final banner = banners[index];
                          final bool isDefault = banner['id'].toString().startsWith('default-');
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: CachedNetworkImage(
                                imageUrl: banner['image_url'] ?? '',
                                width: 50, height: 50, fit: BoxFit.cover,
                                placeholder: (context, url) => Container(
                                  width: 50, height: 50, color: Colors.grey.shade200,
                                  child: const Center(child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.primaryForest))),
                                ),
                                errorWidget: (context, url, error) => Container(width: 50, height: 50, color: Colors.grey, child: const Icon(LucideIcons.image, size: 20)),
                              ),
                            ),
                            title: Text(banner['title'] ?? 'Untitled Slide', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: const Text('Action:', style: TextStyle(fontSize: 10, color: AppColors.textGrey)),
                            trailing: isDefault
                                ? Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(4)),
                                    child: const Text('System', style: TextStyle(fontSize: 9, color: AppColors.textGrey, fontWeight: FontWeight.bold)),
                                  )
                                : IconButton(
                                    icon: const Icon(LucideIcons.trash2, color: AppColors.errorRed, size: 18),
                                    onPressed: () async {
                                      final success = await walletProvider.deleteMarketingBanner(banner['id']);
                                      if (success && context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('Banner slide deleted successfully!')),
                                        );
                                      }
                                    },
                                  ),
                          );
                        },
                      ),
                    const Divider(height: 24),
                    const Text('Add New Marketing Slide Banner:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: bannerTitleController,
                      decoration: InputDecoration(
                        labelText: 'Banner Slide Title (Headline)',
                        labelStyle: const TextStyle(fontSize: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: bannerImageUrlController,
                      decoration: InputDecoration(
                        labelText: 'Banner Image URL (Unsplash or web link)',
                        labelStyle: const TextStyle(fontSize: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: bannerActionUrlController,
                      decoration: InputDecoration(
                        labelText: 'Action Redirect Path (e.g. /budgeting or /transfers)',
                        labelStyle: const TextStyle(fontSize: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton.icon(
                        onPressed: isSavingBanner ? null : () async {
                          final img = bannerImageUrlController.text.trim();
                          final title = bannerTitleController.text.trim();
                          final action = bannerActionUrlController.text.trim();

                          if (img.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Please provide an image URL!'), backgroundColor: AppColors.errorRed),
                            );
                            return;
                          }
                          await onAddBanner();
                          final success = await walletProvider.addMarketingBanner(img, title, action);
                          if (success && context.mounted) {
                            bannerImageUrlController.clear();
                            bannerTitleController.clear();
                            bannerActionUrlController.clear();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Banner slide added successfully!'), backgroundColor: AppColors.successGreen),
                            );
                          } else if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Failed to add banner.'), backgroundColor: AppColors.errorRed),
                            );
                          }
                        },
                        icon: isSavingBanner
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Icon(LucideIcons.plus, size: 16),
                        label: const Text('Add Marketing Slide'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryForest,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
