import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';

/// Clean modal picker allowing instant switching between English, Hausa, Igbo, and Yorùbá.
class LanguagePickerSheet {
  static Future<void> show(BuildContext context) async {
    final isDesktop = MediaQuery.of(context).size.width >= 760;
    if (isDesktop) {
      await showDialog(
        context: context,
        builder: (ctx) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: const _LanguagePickerBody(),
          ),
        ),
      );
      return;
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _LanguagePickerBody(isBottomSheet: true),
    );
  }
}

class _LanguagePickerBody extends StatelessWidget {
  final bool isBottomSheet;
  const _LanguagePickerBody({this.isBottomSheet = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final localeProvider = Provider.of<LocaleProvider>(context);
    final bg = isDark ? const Color(0xFF141B19) : Colors.white;
    final titleColor = isDark ? Colors.white : AppColors.textDark;
    final muted = isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, isBottomSheet ? 28 : 20),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: isBottomSheet
            ? const BorderRadius.vertical(top: Radius.circular(24))
            : BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isBottomSheet)
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primaryForest.withValues(alpha: isDark ? 0.4 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  LucideIcons.globe,
                  size: 18,
                  color: isDark ? AppColors.accentLime : AppColors.primaryForest,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('choose_language'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                      ),
                    ),
                    Text(
                      context.tr('choose_language_sub'),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(LucideIcons.x, size: 18, color: muted),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (final lang in AppLanguage.values) ...[
            _buildLangTile(
              context,
              lang: lang,
              selected: localeProvider.language == lang,
              isDark: isDark,
              onTap: () async {
                await localeProvider.setLanguage(lang);
                if (!context.mounted) return;
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(localeProvider.tr('language_changed', {'lang': lang.nativeName})),
                    backgroundColor: AppColors.primaryForest,
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
            ),
            if (lang != AppLanguage.values.last) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildLangTile(
    BuildContext context, {
    required AppLanguage lang,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final borderColor = selected
        ? (isDark ? AppColors.accentLime : AppColors.primaryForest)
        : (isDark ? const Color(0xFF26302E) : Colors.grey.shade200);
    final tileBg = selected
        ? (isDark ? AppColors.primaryForest.withValues(alpha: 0.35) : const Color(0xFFEDF7F2))
        : (isDark ? const Color(0xFF192220) : const Color(0xFFF9FAFB));

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: tileBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: selected ? AppColors.primaryForest : (isDark ? Colors.white10 : Colors.white),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: isDark ? Colors.white12 : Colors.grey.shade200),
              ),
              alignment: Alignment.center,
              child: Text(
                lang.shortCode,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? AppColors.accentLime : (isDark ? Colors.white : AppColors.primaryForest),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lang.nativeName,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : AppColors.textDark,
                    ),
                  ),
                  if (lang.nativeName != lang.englishName)
                    Text(
                      lang.englishName,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey,
                      ),
                    ),
                ],
              ),
            ),
            if (selected)
              Icon(
                LucideIcons.checkCircle2,
                size: 20,
                color: isDark ? AppColors.accentLime : AppColors.primaryForest,
              ),
          ],
        ),
      ),
    );
  }
}
