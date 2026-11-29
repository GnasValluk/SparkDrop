import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:meshgate/core/state/app_state.dart';
import 'package:meshgate/core/theme/tokens.dart';
import 'package:meshgate/core/widgets/mesh_card.dart';
import 'package:meshgate/core/widgets/section_header.dart';
import 'package:meshgate/l10n/generated/app_localizations.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = MeshPalette.of(context);
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    final settings = ref.watch(appSettingsProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(MeshSpacing.xxxl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeader(
                title: l10n.settingsTitle,
                subtitle: l10n.settingsSubtitle,
              ),
              const SizedBox(height: MeshSpacing.xxxl),
              _SettingsSection(
                title: l10n.general,
                children: [
                  _SettingRow(
                    title: l10n.deviceName,
                    trailing: _ValueText('Gnas-Desktop'),
                    onTap: () => _rename(context, l10n),
                  ),
                  _SettingRow(
                    title: l10n.language,
                    trailing: _PillSelector<String>(
                      selected: locale.languageCode,
                      options: const [('vi', 'Tiếng Việt'), ('en', 'English')],
                      onChanged: (code) =>
                          ref.read(localeProvider.notifier).set(Locale(code)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MeshSpacing.xxl),
              _SettingsSection(
                title: l10n.appearance,
                children: [
                  _SettingRow(
                    title: l10n.appearance,
                    trailing: _PillSelector<ThemeMode>(
                      selected: themeMode,
                      options: [
                        (ThemeMode.system, l10n.themeSystem),
                        (ThemeMode.light, l10n.themeLight),
                        (ThemeMode.dark, l10n.themeDark),
                      ],
                      onChanged: (mode) =>
                          ref.read(themeModeProvider.notifier).set(mode),
                    ),
                  ),
                  _SettingRow(
                    title: l10n.reduceMotion,
                    subtitle: l10n.reduceMotionHint,
                    trailing: Switch.adaptive(
                      value: settings.reduceMotion,
                      onChanged: (value) => ref
                          .read(appSettingsProvider.notifier)
                          .setReduceMotion(value),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MeshSpacing.xxl),
              _SettingsSection(
                title: l10n.transferSettings,
                children: [
                  _SettingRow(
                    title: l10n.downloadFolder,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ValueText('~/Downloads/Meshgate'),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: palette.textTertiary,
                        ),
                      ],
                    ),
                    onTap: () => _toast(context, l10n.demoNotice),
                  ),
                  _SettingRow(
                    title: l10n.autoAccept,
                    subtitle: l10n.autoAcceptHint,
                    trailing: Switch.adaptive(
                      value: settings.autoAccept,
                      onChanged: (value) => ref
                          .read(appSettingsProvider.notifier)
                          .setAutoAccept(value),
                    ),
                  ),
                  _SettingRow(
                    title: l10n.maxThreads,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 140,
                          child: Slider(
                            value: settings.maxThreads.toDouble(),
                            min: 2,
                            max: 8,
                            divisions: 6,
                            onChanged: (value) => ref
                                .read(appSettingsProvider.notifier)
                                .setMaxThreads(value.round()),
                          ),
                        ),
                        SizedBox(
                          width: 18,
                          child: Text(
                            '${settings.maxThreads}',
                            style: MeshType.mono(
                              size: 12,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MeshSpacing.xxl),
              _SettingsSection(
                title: l10n.security,
                children: [
                  _SettingRow(
                    title: l10n.trustedDevices,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_user_rounded,
                          size: 15,
                          color: palette.success,
                        ),
                        const SizedBox(width: 6),
                        _ValueText('2'),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: palette.textTertiary,
                        ),
                      ],
                    ),
                    onTap: () => context.go('/devices'),
                  ),
                  _SettingRow(
                    title: l10n.diagnostics,
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: palette.textTertiary,
                    ),
                    onTap: () => context.push('/diagnostics'),
                  ),
                  _SettingRow(
                    title: l10n.exportLogs,
                    subtitle: l10n.logsHint,
                    trailing: Icon(
                      Icons.ios_share_rounded,
                      size: 18,
                      color: palette.textTertiary,
                    ),
                    onTap: () => _toast(context, l10n.demoNotice),
                  ),
                ],
              ),
              const SizedBox(height: MeshSpacing.xxl),
              _SettingsSection(
                title: l10n.about,
                children: [
                  _SettingRow(
                    title: 'Meshgate',
                    subtitle: l10n.tagline,
                    trailing: _ValueText('0.1.0 · M0'),
                  ),
                  _SettingRow(
                    title: l10n.version,
                    trailing: _ValueText('Flutter 3.41 · Rust 1.100'),
                  ),
                  _SettingRow(
                    title: l10n.security,
                    subtitle: 'TLS 1.3 · BLAKE3 · AES-256-GCM',
                    trailing: Icon(
                      Icons.shield_outlined,
                      size: 18,
                      color: palette.accentText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MeshSpacing.huge),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, AppLocalizations l10n) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(l10n: l10n),
    );
    if (name != null && context.mounted) {
      _toast(context, name);
    }
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), width: 420));
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: text.labelSmall?.copyWith(
            color: palette.textTertiary,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: MeshSpacing.sm),
        MeshCard(
          padding: const EdgeInsets.symmetric(horizontal: MeshSpacing.lg),
          liftOnHover: false,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i != children.length - 1)
                  Divider(color: palette.border, height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: text.bodyMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: text.labelSmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: MeshSpacing.md),
            trailing!,
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MeshRadii.sm),
      child: content,
    );
  }
}

class _ValueText extends StatelessWidget {
  const _ValueText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    return Text(
      text,
      style: MeshType.mono(size: 12, color: palette.textSecondary),
    );
  }
}

class _PillSelector<T> extends StatelessWidget {
  const _PillSelector({
    required this.selected,
    required this.options,
    required this.onChanged,
  });

  final T selected;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.surfaceSunken,
        borderRadius: BorderRadius.circular(MeshRadii.sm),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (value, label) in options)
            GestureDetector(
              onTap: () => onChanged(value),
              child: AnimatedContainer(
                duration: MeshMotion.fast,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: value == selected
                      ? palette.surfaceRaised
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(MeshRadii.xs),
                  border: Border.all(
                    color: value == selected
                        ? palette.border
                        : Colors.transparent,
                  ),
                  boxShadow: value == selected && !palette.isDark
                      ? MeshShadows.e1
                      : null,
                ),
                child: Text(
                  label,
                  style: text.labelSmall?.copyWith(
                    color: value == selected
                        ? palette.textPrimary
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

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.l10n});

  final AppLocalizations l10n;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  final _controller = TextEditingController(text: 'Gnas-Desktop');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.l10n.deviceName),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.laptop_windows_rounded, size: 18),
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.l10n.commonDone),
        ),
      ],
    );
  }
}
