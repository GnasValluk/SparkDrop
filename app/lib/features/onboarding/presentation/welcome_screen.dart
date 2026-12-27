import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/desktop/app_installer.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// First-run welcome used by the single-file Windows launcher.
///
/// It collects the shell-level choices that need to exist before the main
/// window is useful: language, theme, install folder and desktop shortcut.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  late String _installDir = AppPreferences.instance.installDir.isEmpty
      ? AppPreferences.defaultInstallDir
      : AppPreferences.instance.installDir;
  late bool _shortcut = AppPreferences.instance.createShortcut;
  bool _busy = false;
  double _progress = 0;
  SparkLogoPhase _logoPhase = SparkLogoPhase.start;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final locale = ref.watch(localeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final receiveFolder = ref.watch(receiveFolderProvider);
    final wide = MediaQuery.sizeOf(context).width >= 980;

    final hero = _Hero(
      l10n: l10n,
      palette: palette,
      compact: !wide,
      phase: _logoPhase,
    );
    final setup = SparkCard(
      padding: const EdgeInsets.all(SparkSpacing.xxl),
      liftOnHover: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.welcomeSetup,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: SparkSpacing.xs),
          Text(
            l10n.welcomeSetupBody,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: palette.textSecondary),
          ),
          const SizedBox(height: SparkSpacing.xl),
          _Label(l10n.welcomeLanguage),
          const SizedBox(height: SparkSpacing.sm),
          _ChoiceRow<String>(
            selected: locale.languageCode,
            options: const [('vi', 'Tiếng Việt'), ('en', 'English')],
            onChanged: (code) =>
                ref.read(localeProvider.notifier).set(Locale(code)),
          ),
          const SizedBox(height: SparkSpacing.lg),
          _Label(l10n.welcomeTheme),
          const SizedBox(height: SparkSpacing.sm),
          _ChoiceRow<ThemeMode>(
            selected: themeMode,
            options: [
              (ThemeMode.system, l10n.themeSystem),
              (ThemeMode.light, l10n.themeLight),
              (ThemeMode.dark, l10n.themeDark),
            ],
            onChanged: (mode) => ref.read(themeModeProvider.notifier).set(mode),
          ),
          if (Platform.isWindows) ...[
            const SizedBox(height: SparkSpacing.lg),
            _Label(l10n.welcomeFolder),
            const SizedBox(height: SparkSpacing.sm),
            _FolderPicker(
              path: _installDir,
              hint: l10n.welcomeFolderHint,
              buttonLabel: l10n.welcomeChooseFolder,
              onPick: _chooseFolder,
            ),
            const SizedBox(height: SparkSpacing.md),
            _ToggleRow(
              title: l10n.welcomeShortcut,
              subtitle: l10n.welcomeShortcutHint,
              value: _shortcut,
              onChanged: (value) {
                setState(() => _shortcut = value);
                AppPreferences.instance.saveShortcut(value);
              },
            ),
          ],
          if (Platform.isAndroid) ...[
            const SizedBox(height: SparkSpacing.lg),
            _Label(l10n.welcomeReceiveFolder),
            const SizedBox(height: SparkSpacing.sm),
            _FolderPicker(
              path: receiveFolder,
              hint: l10n.welcomeReceiveFolderHint,
              buttonLabel: l10n.welcomeChooseFolder,
              onPick: _chooseReceiveFolder,
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: SparkSpacing.lg),
            LinearProgressIndicator(
              value: _progress <= 0 ? null : _progress,
              minHeight: 4,
            ),
            const SizedBox(height: SparkSpacing.sm),
            Text(
              l10n.welcomeInstalling,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: palette.textSecondary),
            ),
          ],
          const SizedBox(height: SparkSpacing.xl),
          // OverflowBar keeps both actions usable on narrow windows and with
          // large text instead of overflowing the card.
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: SparkSpacing.sm,
            overflowSpacing: SparkSpacing.sm,
            children: [
              TextButton(
                onPressed: _busy ? null : _skip,
                child: Text(l10n.welcomeSkip),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : _finish,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text(l10n.welcomeStart),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.md),
          Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 14,
                color: palette.textTertiary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.encryptedNote,
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(color: palette.textTertiary),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(
            SparkSpacing.gutter(MediaQuery.sizeOf(context).width),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Padding(
                            padding: const EdgeInsets.only(
                              right: SparkSpacing.huge,
                            ),
                            child: hero,
                          ),
                        ),
                        Expanded(flex: 5, child: setup),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        hero,
                        const SizedBox(height: SparkSpacing.xxl),
                        setup,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _chooseFolder() async {
    try {
      final paths = await NodeService.instance.pickPaths(
        folders: true,
        multiple: false,
      );
      if (!mounted || paths.isEmpty) return;
      setState(() => _installDir = paths.first);
    } catch (error) {
      if (mounted) _toast('$error');
    }
  }

  Future<void> _chooseReceiveFolder() async {
    try {
      final picked = await PlatformIntegration.pickReceiveFolder();
      if (!mounted) return;
      if (picked.unavailable) {
        _toast(AppLocalizations.of(context).receiveFolderUnavailable);
        return;
      }
      final name = picked.name;
      if (name == null) return;
      await ref.read(receiveFolderProvider.notifier).set(name);
      await ref
          .read(nodeProvider.notifier)
          .refreshReceiveDestination(ensureStorageAccess: true);
      ref.read(nodeProvider.notifier).retryPublishes(prompt: true);
    } catch (error) {
      if (mounted) _toast('$error');
    }
  }

  Future<void> _finish() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _progress = 0;
    });
    try {
      if (Platform.isAndroid) {
        await PlatformIntegration.setOnboardingState(1);
        AppPreferences.instance.onboarded = true;
        await _settleLogo();
        if (mounted) context.go('/');
        return;
      }
      await AppInstaller.install(
        destination: _installDir,
        onProgress: (copied, total) {
          if (!mounted || total <= 0) return;
          setState(() => _progress = copied / total);
        },
      );
      var shortcutCreated = true;
      if (_shortcut) {
        shortcutCreated = await AppInstaller.createShortcut(
          destination: _installDir,
        );
      }
      await AppPreferences.instance.completeOnboarding(
        installDir: _installDir,
        createShortcut: _shortcut,
      );
      if (!mounted) return;
      if (_shortcut && !shortcutCreated) {
        _toast(l10n.welcomeShortcutFailed);
      }
      await _settleLogo();
      if (mounted) context.go('/');
    } catch (error) {
      if (!mounted) return;
      _toast(l10n.welcomeInstallFailed('$error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip() async {
    if (Platform.isAndroid) {
      await PlatformIntegration.setOnboardingState(1);
      AppPreferences.instance.onboarded = true;
    } else {
      await AppPreferences.instance.completeOnboarding(
        installDir: _installDir,
        createShortcut: false,
      );
    }
    await _settleLogo();
    if (mounted) context.go('/');
  }

  /// Plays the short end phase before leaving the welcome route.
  Future<void> _settleLogo() async {
    if (!mounted) return;
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    setState(() => _logoPhase = SparkLogoPhase.end);
    if (reduced) return;
    await Future<void>.delayed(const Duration(milliseconds: 520));
  }

  void _toast(String message) {
    showSparkNotice(context, message: message);
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.l10n,
    required this.palette,
    required this.compact,
    required this.phase,
  });

  final AppLocalizations l10n;
  final SparkPalette palette;
  final bool compact;
  final SparkLogoPhase phase;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: compact
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        SparkLogo(size: compact ? 92 : 128, phase: phase, showGlow: true),
        const SizedBox(height: SparkSpacing.xl),
        Text(
          l10n.welcomeTitle,
          textAlign: compact ? TextAlign.center : TextAlign.start,
          style: text.displaySmall,
        ),
        const SizedBox(height: SparkSpacing.md),
        Text(
          l10n.welcomeBody,
          textAlign: compact ? TextAlign.center : TextAlign.start,
          style: text.bodyMedium?.copyWith(color: palette.textSecondary),
        ),
        const SizedBox(height: SparkSpacing.xl),
        Wrap(
          spacing: SparkSpacing.sm,
          runSpacing: SparkSpacing.sm,
          alignment: compact ? WrapAlignment.center : WrapAlignment.start,
          children: [
            _FeatureChip(
              icon: Icons.wifi_tethering_rounded,
              label: l10n.welcomeFeatureLocal,
            ),
            _FeatureChip(
              icon: Icons.shield_outlined,
              label: l10n.welcomeFeatureEncrypted,
            ),
            _FeatureChip(
              icon: Icons.bolt_rounded,
              label: l10n.welcomeFeatureFast,
            ),
          ],
        ),
      ],
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.brandSoft,
        borderRadius: BorderRadius.circular(SparkRadii.pill),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: palette.accentText),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: palette.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: SparkPalette.of(context).textTertiary,
      ),
    );
  }
}

class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.selected,
    required this.options,
    required this.onChanged,
  });

  final T selected;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.surfaceSunken,
        borderRadius: BorderRadius.circular(SparkRadii.sm),
        border: Border.all(color: palette.border),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final (value, label) in options)
            GestureDetector(
              onTap: () => onChanged(value),
              child: AnimatedContainer(
                duration: SparkMotion.fast,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: value == selected
                      ? palette.brandSoft
                      : palette.brandSoft.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(SparkRadii.xs),
                  border: Border.all(
                    color: value == selected
                        ? palette.borderStrong
                        : palette.borderStrong.withValues(alpha: 0),
                  ),
                ),
                child: Text(
                  label,
                  style: text.labelMedium?.copyWith(
                    color: value == selected
                        ? palette.accentText
                        : palette.textTertiary,
                    fontVariations: [
                      FontVariation('wght', value == selected ? 600 : 500),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FolderPicker extends StatelessWidget {
  const _FolderPicker({
    required this.path,
    required this.hint,
    required this.buttonLabel,
    required this.onPick,
  });

  final String path;
  final String hint;
  final String buttonLabel;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(SparkSpacing.md),
      decoration: BoxDecoration(
        color: palette.surfaceSunken,
        borderRadius: BorderRadius.circular(SparkRadii.md),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_outlined, size: 18, color: palette.accentText),
              const SizedBox(width: SparkSpacing.sm),
              Expanded(
                child: Text(
                  path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SparkType.mono(size: 12, color: palette.textPrimary),
                ),
              ),
              const SizedBox(width: SparkSpacing.sm),
              OutlinedButton(onPressed: onPick, child: Text(buttonLabel)),
            ],
          ),
          const SizedBox(height: SparkSpacing.sm),
          Text(
            hint,
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: palette.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: text.bodyMedium),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: text.labelSmall?.copyWith(color: palette.textTertiary),
              ),
            ],
          ),
        ),
        Switch.adaptive(value: value, onChanged: onChanged),
      ],
    );
  }
}
