import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/app_info.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/desktop/app_installer.dart';
import 'package:sparkdrop/core/desktop/app_maintenance.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/platform/receive_folders.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    final settings = ref.watch(appSettingsProvider);
    final node = ref.watch(nodeProvider);
    final receiveFolder = ref.watch(receiveFolderProvider);
    final status = node.snapshot.status;
    final trustedCount = node.snapshot.trustedPeers.length;

    return PageScroll(
      maxWidth: 900,
      header: PageHeader(
        title: l10n.settingsTitle,
        subtitle: l10n.settingsSubtitle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SettingsSection(
            title: l10n.general,
            children: [
              _SettingRow(
                title: l10n.deviceName,
                trailing: _ValueText(status?.name ?? '—'),
                onTap: () => _rename(context, ref, status?.name ?? ''),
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
          const SizedBox(height: SparkSpacing.xxl),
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
                subtitle: l10n.motionHint,
                trailing: _PillSelector<MotionPreference>(
                  selected: settings.motion,
                  options: [
                    (MotionPreference.full, l10n.motionFull),
                    (MotionPreference.reduced, l10n.motionReduced),
                    (MotionPreference.off, l10n.motionOff),
                  ],
                  onChanged: (value) =>
                      ref.read(appSettingsProvider.notifier).setMotion(value),
                ),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.xxl),
          _SettingsSection(
            title: l10n.systemSection,
            children: [
              _SettingRow(
                title: l10n.notifications,
                subtitle: l10n.notificationsHint,
                trailing: Switch.adaptive(
                  value: settings.notifications,
                  onChanged: (value) => ref
                      .read(appSettingsProvider.notifier)
                      .setNotifications(value),
                ),
              ),
              if (settings.notifications) ...[
                _SettingRow(
                  title: l10n.notifyOffers,
                  subtitle: l10n.notifyOffersHint,
                  trailing: Switch.adaptive(
                    value: settings.notifyOffers,
                    onChanged: (value) => ref
                        .read(appSettingsProvider.notifier)
                        .setNotifyOffers(value),
                  ),
                ),
                _SettingRow(
                  title: l10n.notifyStarted,
                  subtitle: l10n.notifyStartedHint,
                  trailing: Switch.adaptive(
                    value: settings.notifyStarted,
                    onChanged: (value) => ref
                        .read(appSettingsProvider.notifier)
                        .setNotifyStarted(value),
                  ),
                ),
                _SettingRow(
                  title: l10n.notifyResults,
                  subtitle: l10n.notifyResultsHint,
                  trailing: Switch.adaptive(
                    value: settings.notifyResults,
                    onChanged: (value) => ref
                        .read(appSettingsProvider.notifier)
                        .setNotifyResults(value),
                  ),
                ),
                _SettingRow(
                  title: l10n.notifyPairing,
                  subtitle: l10n.notifyPairingHint,
                  trailing: Switch.adaptive(
                    value: settings.notifyPairing,
                    onChanged: (value) => ref
                        .read(appSettingsProvider.notifier)
                        .setNotifyPairing(value),
                  ),
                ),
                _SettingRow(
                  title: l10n.notifyChat,
                  subtitle: l10n.notifyChatHint,
                  trailing: Switch.adaptive(
                    value: settings.notifyChat,
                    onChanged: (value) => ref
                        .read(appSettingsProvider.notifier)
                        .setNotifyChat(value),
                  ),
                ),
                _SettingRow(
                  title: l10n.notifyOnlyBackground,
                  subtitle: l10n.notifyOnlyBackgroundHint,
                  trailing: Switch.adaptive(
                    value: settings.notifyOnlyBackground,
                    onChanged: (value) => ref
                        .read(appSettingsProvider.notifier)
                        .setNotifyOnlyBackground(value),
                  ),
                ),
              ],
            ],
          ),
          if (Platform.isWindows) ...[
            const SizedBox(height: SparkSpacing.xxl),
            _SettingsSection(
              title: l10n.desktopSection,
              children: [
                _SettingRow(
                  title: l10n.minimizeToTray,
                  subtitle: l10n.minimizeToTrayHint,
                  trailing: Switch.adaptive(
                    value: settings.minimizeToTray,
                    onChanged: (value) => ref
                        .read(appSettingsProvider.notifier)
                        .setMinimizeToTray(value),
                  ),
                ),
                _SettingRow(
                  title: l10n.createShortcut,
                  trailing: Icon(
                    Icons.shortcut_rounded,
                    size: 18,
                    color: palette.textTertiary,
                  ),
                  onTap: () => _createShortcut(context),
                ),
              ],
            ),
          ],
          const SizedBox(height: SparkSpacing.xxl),
          _SettingsSection(
            title: l10n.transferSettings,
            children: [
              _SettingRow(
                title: l10n.downloadFolder,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 230),
                      child: _ValueText(
                        Platform.isAndroid
                            ? receiveFolder
                            : status?.receiveDir ?? kDesktopReceiveFolderLabel,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: palette.textTertiary,
                    ),
                  ],
                ),
                onTap: () => _chooseFolder(context, ref),
              ),
              _SettingRow(
                title: l10n.autoAccept,
                subtitle: l10n.autoAcceptHint,
                trailing: Switch.adaptive(
                  value: status?.autoAccept ?? false,
                  onChanged: (value) =>
                      ref.read(nodeProvider.notifier).setAutoAccept(value),
                ),
              ),
              _SettingRow(
                title: l10n.autoSelectRoutes,
                subtitle: l10n.autoSelectRoutesHint,
                trailing: Switch.adaptive(
                  value: status?.autoSelectRoutes ?? true,
                  onChanged: (value) => ref
                      .read(nodeProvider.notifier)
                      .setAutoSelectRoutes(value),
                ),
              ),
              _SettingRow(
                title: l10n.transferProfile,
                subtitle: l10n.profileHint,
                trailing: DropdownButton<String>(
                  value: status?.transferProfile ?? 'auto',
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final profile in const [
                      'auto',
                      'weak_wifi',
                      'fast_lan',
                      'custom',
                    ])
                      DropdownMenuItem(
                        value: profile,
                        child: Text(switch (profile) {
                          'weak_wifi' => l10n.profileWeakWifi,
                          'fast_lan' => l10n.profileFastLan,
                          'custom' => l10n.profileCustom,
                          _ => l10n.profileAuto,
                        }),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    ref.read(nodeProvider.notifier).setTransferProfile(value);
                  },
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
                        value:
                            (status?.maxThreads == null ||
                                status!.maxThreads < 2)
                            ? 6
                            : status.maxThreads.clamp(2, 8).toDouble(),
                        min: 2,
                        max: 8,
                        divisions: 6,
                        onChanged: (value) => ref
                            .read(nodeProvider.notifier)
                            .setMaxThreads(value.round()),
                      ),
                    ),
                    SizedBox(
                      width: 20,
                      child: Text(
                        '${status?.maxThreads == 0 ? 6 : status?.maxThreads ?? 6}',
                        style: SparkType.mono(
                          size: 12,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _SettingRow(
                title: l10n.port,
                subtitle: l10n.portHint,
                trailing: _ValueText('${status?.port ?? '—'}'),
                onTap: () => _editPort(context, ref, status?.port ?? 0),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.xxl),
          _SettingsSection(
            title: l10n.security,
            children: [
              _SettingRow(
                title: l10n.trustedDevices,
                subtitle: l10n.devicesRowHint,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_user_rounded,
                      size: 15,
                      color: palette.success,
                    ),
                    const SizedBox(width: 6),
                    _ValueText('$trustedCount'),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: palette.textTertiary,
                    ),
                  ],
                ),
                onTap: () => context.push('/trusted'),
              ),
              _SettingRow(
                title: l10n.historyTitle,
                subtitle: l10n.historyRowHint,
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: palette.textTertiary,
                ),
                onTap: () => context.push('/history'),
              ),
              _SettingRow(
                title: l10n.connectionCenter,
                subtitle: l10n.connectionRowHint,
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: palette.textTertiary,
                ),
                onTap: () => context.push('/connection'),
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
                onTap: () => _exportLogs(context, ref),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.xxl),
          _SettingsSection(
            title: l10n.about,
            children: [
              const _AboutLogo(),
              _SettingRow(
                title: 'SparkDrop',
                subtitle: l10n.tagline,
                trailing: _ValueText('$appVersion · $appStage'),
              ),
              _SettingRow(
                title: l10n.version,
                trailing: _ValueText(
                  'Flutter 3.41 · Rust ${node.bridgeVersion ?? '—'}',
                ),
              ),
              _SettingRow(
                title: l10n.github,
                subtitle: l10n.githubHint,
                trailing: Icon(
                  Icons.open_in_new_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
                onTap: () => _openRepository(context),
              ),
              _SettingRow(
                title: l10n.security,
                subtitle: 'TLS 1.3 · BLAKE3 · AES-256-GCM',
                trailing: Icon(
                  Icons.shield_outlined,
                  size: 18,
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
          if (AppMaintenance.supported) ...[
            const SizedBox(height: SparkSpacing.xxl),
            _SettingsSection(
              title: l10n.maintenance,
              children: [
                _SettingRow(
                  title: l10n.resetApp,
                  subtitle: l10n.resetAppHint,
                  destructive: true,
                  trailing: Icon(
                    Icons.restart_alt_rounded,
                    size: 18,
                    color: palette.danger,
                  ),
                  onTap: () => _confirmReset(context),
                ),
                _SettingRow(
                  title: l10n.uninstallApp,
                  subtitle: l10n.uninstallAppHint,
                  destructive: true,
                  trailing: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: palette.danger,
                  ),
                  onTap: () => _confirmUninstall(context),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) =>
          _RenameDialog(name: current, l10n: AppLocalizations.of(context)),
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      await ref.read(nodeProvider.notifier).setDeviceName(name.trim());
    } catch (error) {
      if (context.mounted) _toast(context, '$error');
    }
  }

  Future<void> _chooseFolder(BuildContext context, WidgetRef ref) async {
    try {
      if (Platform.isAndroid) {
        final picked = await PlatformIntegration.pickReceiveFolder();
        if (!context.mounted) return;
        if (picked.unavailable) {
          _toast(
            context,
            AppLocalizations.of(context).receiveFolderUnavailable,
          );
          return;
        }
        final name = picked.name;
        if (name == null) return;
        await ref.read(receiveFolderProvider.notifier).set(name);
        await ref
            .read(nodeProvider.notifier)
            .refreshReceiveDestination(ensureStorageAccess: true);
        ref.read(nodeProvider.notifier).retryPublishes(prompt: true);
        return;
      }
      final paths = await NodeService.instance.pickPaths(
        folders: true,
        multiple: false,
      );
      if (paths.isEmpty) return;
      await ref.read(nodeProvider.notifier).setReceiveDir(paths.first);
    } catch (error) {
      if (context.mounted) _toast(context, '$error');
    }
  }

  Future<void> _editPort(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final l10n = AppLocalizations.of(context);
    final value = await showDialog<String>(
      context: context,
      builder: (context) =>
          _PortDialog(l10n: l10n, port: current == 0 ? 47200 : current),
    );
    if (value == null) return;
    final port = int.tryParse(value.trim());
    if (port == null || port < 1024 || port > 65535) {
      if (context.mounted) _toast(context, l10n.portInvalid);
      return;
    }
    try {
      await ref.read(nodeProvider.notifier).setPort(port);
      if (context.mounted) _toast(context, l10n.portRestart);
    } catch (error) {
      if (context.mounted) _toast(context, '$error');
    }
  }

  Future<void> _createShortcut(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final created = await AppInstaller.createShortcut();
    if (context.mounted) {
      _toast(context, created ? l10n.shortcutCreated : l10n.shortcutFailed);
    }
  }

  Future<void> _exportLogs(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    try {
      final path = await ref.read(nodeProvider.notifier).exportLogs();
      if (context.mounted) _toast(context, l10n.logsExported(path));
    } catch (error) {
      if (!context.mounted) return;
      final message = error is PublishException
          ? (error.code == 'permission_denied'
                ? l10n.logsExportPermissionDenied
                : l10n.logsExportFailed(error.code))
          : l10n.logsExportFailed('$error');
      _toast(context, message);
    }
  }

  Future<void> _confirmReset(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _confirmDestructive(
      context,
      title: l10n.resetConfirmTitle,
      body: l10n.resetConfirmBody,
      action: l10n.resetConfirmAction,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await AppMaintenance.resetApp();
    } catch (error) {
      if (context.mounted) _toast(context, '$error');
    }
  }

  Future<void> _confirmUninstall(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _confirmDestructive(
      context,
      title: l10n.uninstallConfirmTitle,
      body: l10n.uninstallConfirmBody,
      action: l10n.uninstallConfirmAction,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await AppMaintenance.uninstallApp();
    } catch (error) {
      if (context.mounted) _toast(context, '$error');
    }
  }

  Future<bool> _confirmDestructive(
    BuildContext context, {
    required String title,
    required String body,
    required String action,
  }) async {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: palette.danger),
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(body),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.danger,
              foregroundColor: palette.isDark ? palette.canvas : Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _openRepository(BuildContext context) async {
    final opened = await PlatformIntegration.openUrl(githubRepoUrl);
    if (!opened && context.mounted) {
      _toast(context, AppLocalizations.of(context).openLinkFailed);
    }
  }

  void _toast(BuildContext context, String message) {
    showSparkNotice(context, message: message);
  }
}

class _AboutLogo extends StatefulWidget {
  const _AboutLogo();

  @override
  State<_AboutLogo> createState() => _AboutLogoState();
}

class _AboutLogoState extends State<_AboutLogo> {
  SparkLogoPhase _phase = SparkLogoPhase.loop;

  void _replay() {
    // Pass through idle for one frame so SparkLogo sees a new request and
    // restarts the start phase from t=0.
    setState(() => _phase = SparkLogoPhase.idle);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _phase = SparkLogoPhase.start);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SparkSpacing.md),
      child: Row(
        children: [
          SparkLogo(size: 56, phase: _phase, showGlow: true),
          const SizedBox(width: SparkSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('SparkDrop', style: text.titleSmall),
                const SizedBox(height: 2),
                Text(
                  l10n.logoAnimationHint,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.replayLogo,
            onPressed: _replay,
            icon: Icon(
              Icons.replay_rounded,
              size: 18,
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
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
        const SizedBox(height: SparkSpacing.sm),
        SparkCard(
          padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.lg),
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
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: text.bodyMedium?.copyWith(
            color: destructive ? palette.danger : null,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          ),
        ],
      ],
    );

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 500;
        final Widget body;
        if (compact && trailing != null) {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              copy,
              const SizedBox(height: SparkSpacing.sm),
              Align(alignment: Alignment.centerLeft, child: trailing),
            ],
          );
        } else {
          body = Row(
            children: [
              Expanded(child: copy),
              if (trailing != null) ...[
                const SizedBox(width: SparkSpacing.md),
                trailing!,
              ],
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: body,
        );
      },
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SparkRadii.sm),
      child: content,
    );
  }
}

class _ValueText extends StatelessWidget {
  const _ValueText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.right,
      style: SparkType.mono(size: 12, color: palette.textSecondary),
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
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: value == selected
                      ? palette.surfaceRaised
                      : palette.surfaceRaised.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(SparkRadii.xs),
                  border: Border.all(
                    color: value == selected
                        ? palette.border
                        : palette.border.withValues(alpha: 0),
                  ),
                  boxShadow: value == selected && !palette.isDark
                      ? SparkShadows.e1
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

class _PortDialog extends StatefulWidget {
  const _PortDialog({required this.l10n, required this.port});

  final AppLocalizations l10n;
  final int port;

  @override
  State<_PortDialog> createState() => _PortDialogState();
}

class _PortDialogState extends State<_PortDialog> {
  late final _controller = TextEditingController(text: '${widget.port}');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.l10n.port),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: TextField(
          controller: _controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.numbers_rounded, size: 18),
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

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.l10n, required this.name});

  final AppLocalizations l10n;
  final String name;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.l10n.deviceName),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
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
