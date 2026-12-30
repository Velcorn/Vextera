import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/utils/room_bridge.dart';
import 'package:extera_next/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';

enum CallApp {
  whatsapp('WhatsApp'),
  signal('Signal');

  const CallApp(this.label);
  final String label;
}

class BridgeCall {
  const BridgeCall(this.app, this.number);

  final CallApp app;
  final String? number;

  // Only accept a phone address from the portal, never its receiver (our
  // account), display name, arbitrary external URL, group ID or private LID.
  static final _whatsapp = RegExp(r'^([1-9][0-9]{6,14})@s\.whatsapp\.net$');
  static final _signal = RegExp(r'^\+([1-9][0-9]{6,14})$');

  static BridgeCall? forRoom(Room room) {
    for (final event in room.bridgeInfo) {
      final protocol = event.content.tryGetMap<String, Object?>('protocol');
      final app = switch (protocol?.tryGet<String>('id')?.toLowerCase()) {
        'whatsapp' => CallApp.whatsapp,
        'signal' => CallApp.signal,
        _ => null,
      };
      if (app == null) continue;
      final channel = event.content.tryGetMap<String, Object?>('channel');
      final id = channel?.tryGet<String>('id') ?? '';
      final pattern = app == CallApp.whatsapp ? _whatsapp : _signal;
      return BridgeCall(app, pattern.firstMatch(id)?.group(1));
    }
    return null;
  }

  Uri? get link {
    final digits = number;
    if (digits == null) return null;
    return switch (app) {
      CallApp.whatsapp => Uri.parse('whatsapp://send?phone=$digits'),
      CallApp.signal => Uri.parse('sgnl://signal.me/#p/+$digits'),
    };
  }

  Future<bool> _launch() async {
    try {
      final uri = link;
      if (PlatformInfos.isAndroid) {
        return await const MethodChannel(
              'xyz.extera.next/bridge_call',
            ).invokeMethod<bool>(app.name, uri?.toString()) ??
            false;
      }
      if (uri == null || !await canLaunchUrl(uri)) return false;
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Exception {
      return false;
    }
  }

  Future<void> open(BuildContext context) async {
    final l10n = L10n.of(context);
    final label = app.label;
    void unavailable() => ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.bridgeCallUnavailable(label))));
    if (!PlatformInfos.isAndroid && number == null) {
      unavailable();
      return;
    }
    final confirmed = await showOkCancelAlertDialog(
      context: context,
      title: l10n.openCallApp(label),
      message: number == null
          ? l10n.chooseBridgeContact(label)
          : l10n.bridgeCallContact(label, '+$number'),
      okLabel: l10n.open,
    );
    if (confirmed != OkCancelResult.ok || !context.mounted) return;
    if (!await _launch() && context.mounted) unavailable();
  }
}
