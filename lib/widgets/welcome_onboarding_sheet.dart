import 'package:flutter/material.dart';
import '../l10n/app_strings.dart';
import '../services/storage_service.dart';
import 'api_key_guide_sheet.dart';

class WelcomeOnboardingSheet {
  static Future<void> show(
    BuildContext context, {
    required VoidCallback onOpenSettings,
  }) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return ValueListenableBuilder<String>(
          valueListenable: AppStrings.uiLocaleNotifier,
          builder: (_, __, ___) {
            final tr = AppStrings.current;
            return SafeArea(
              child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xFF181B21),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                ),
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFF334155),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            tr.welcomeTitle,
                            style: const TextStyle(
                              color: Color(0xFFF1F5F9),
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        // Quick language switch right on first launch
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F1115),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _langPill('EN', tr.isEn, () {
                                AppStrings.setAppLanguage(AppStrings.langEn);
                              }),
                              const SizedBox(width: 2),
                              _langPill('ID', !tr.isEn, () {
                                AppStrings.setAppLanguage(AppStrings.langId);
                              }),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr.welcomeSubtitle,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _featureItem(
                      Icons.shield_outlined,
                      tr.welcomeFeature1Title,
                      tr.welcomeFeature1Desc,
                    ),
                    const SizedBox(height: 10),
                    _featureItem(
                      Icons.key_outlined,
                      tr.welcomeFeature2Title,
                      tr.welcomeFeature2Desc,
                    ),
                    const SizedBox(height: 10),
                    _featureItem(
                      Icons.translate_rounded,
                      tr.welcomeFeature3Title,
                      tr.welcomeFeature3Desc,
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          await StorageService.setOnboardingSeen(true);
                          if (sheetCtx.mounted) {
                            Navigator.pop(sheetCtx);
                          }
                          if (context.mounted) {
                            await ApiKeyGuideSheet.show(context);
                          }
                        },
                        icon: const Icon(Icons.help_outline_rounded, size: 18),
                        label: Text(
                          tr.welcomeCtaGuide,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton(
                        onPressed: () async {
                          await StorageService.setOnboardingSeen(true);
                          if (sheetCtx.mounted) {
                            Navigator.pop(sheetCtx);
                          }
                          onOpenSettings();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F1115),
                          foregroundColor: const Color(0xFFF1F5F9),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
                          tr.welcomeCtaSettings,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: TextButton(
                        onPressed: () async {
                          await StorageService.setOnboardingSeen(true);
                          if (sheetCtx.mounted) {
                            Navigator.pop(sheetCtx);
                          }
                        },
                        child: Text(
                          tr.welcomeCtaSkip,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    await StorageService.setOnboardingSeen(true);
  }

  static Widget _langPill(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF10B981) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : const Color(0xFF94A3B8),
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  static Widget _featureItem(IconData icon, String title, String desc) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1115),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F291E),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: const Color(0xFF10B981)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFFF1F5F9),
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
