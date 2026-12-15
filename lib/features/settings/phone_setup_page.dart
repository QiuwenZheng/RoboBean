import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/section_title.dart';
import '../../core/platform/automation.dart';
import '../../l10n/app_localizations.dart';

const _grantCommand =
    'adb shell pm grant io.github.qiuwenzheng.robobean android.permission.WRITE_SECURE_SETTINGS';

/// 手机操作的开启引导（设计文档 9.4、第 12 节）：先告知隐私，再逐项开启。
class PhoneSetupPage extends ConsumerWidget {
  const PhoneSetupPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final host = ref.watch(automationProvider).host;
    final status = ref.watch(serviceStatusProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(l.phoneControl)),
      body: ListView(
        children: [
          Card.filled(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.phonePrivacy),
            ),
          ),
          SectionTitle(l.setupRequired),
          _SetupTile(
            title: l.accessibilityService,
            subtitle: l.accessibilityServiceHint,
            done: status?.enabled,
            onTap: host.openAccessibilitySettings,
          ),
          if (status?.enabled == false)
            _SetupTile(
              title: l.restrictedSettings,
              subtitle: l.restrictedSettingsHint,
              onTap: host.openAppDetailsSettings,
            ),
          SectionTitle(l.setupRecommended),
          _SetupTile(
            title: l.backgroundActivity,
            subtitle: l.backgroundActivityHint,
            onTap: host.openBackgroundSettings,
          ),
          _SetupTile(
            title: l.batteryOptimization,
            subtitle: l.batteryOptimizationHint,
            done: status?.ignoringBatteryOptimizations,
            onTap: host.requestIgnoreBatteryOptimizations,
          ),
          _SetupTile(
            title: l.notifications,
            subtitle: l.notificationsHint,
            done: status?.notificationsAllowed,
            onTap: host.openNotificationSettings,
          ),
          SectionTitle(l.setupOptional),
          _SetupTile(
            title: l.contacts,
            subtitle: l.contactsHint,
            done: status?.contactsAllowed,
            onTap: host.requestContactsPermission,
          ),
          _SetupTile(
            title: l.autoRestore,
            subtitle: '${l.autoRestoreHint}\n$_grantCommand',
            done: status?.autoRestoreGranted,
            onTap: () async {
              await Clipboard.setData(const ClipboardData(text: _grantCommand));
            },
          ),
        ],
      ),
    );
  }
}

class _SetupTile extends StatelessWidget {
  const _SetupTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.done,
  });

  final String title;
  final String subtitle;
  final Future<void> Function() onTap;

  /// 系统查不到的项为空。
  final bool? done;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: switch (done) {
        true => Icon(Icons.check_circle, color: colors.primary),
        false => Icon(Icons.radio_button_unchecked, color: colors.outline),
        null => Icon(Icons.open_in_new, color: colors.outline),
      },
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
}
