import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/translations.dart';
import '../../providers/settings_provider.dart';

/// Premier lancement : l'utilisateur choisit sa langue, puis entre dans l'app.
class LanguageOnboardingScreen extends ConsumerWidget {
  const LanguageOnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider);
    final selected = ref.watch(settingsProvider).locale.languageCode;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  'Life RPG',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  t.chooseLanguage,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 24),
                ...supportedLanguageCodes.map((code) {
                  final isSelected = code == selected;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isSelected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.24),
                        ),
                      ),
                      title: Text(kLanguageNames[code] ?? code),
                      trailing: isSelected
                          ? const Icon(Icons.radio_button_checked,
                              color: Colors.cyan)
                          : const Icon(Icons.radio_button_unchecked),
                      onTap: () => ref
                          .read(settingsProvider.notifier)
                          .chooseLanguage(Locale(code)),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
