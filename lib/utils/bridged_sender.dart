import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';

// Default puppet and bot localparts of the common mautrix bridges,
// e.g. @telegram_123:server and @telegrambot:server.
final _bridgedLocalpart = RegExp(
  r'^(telegram|whatsapp|signal|discord|instagram|facebook|messenger|meta|'
  r'gmessages|gvoice|googlechat|slack|linkedin|twitter|bluesky|imessage)'
  r'(_|bot$)',
);

bool isKnownBridgeBot(String userId) {
  final localpart = userId.localpart ?? '';
  return _bridgedLocalpart.firstMatch(localpart)?.group(2) == 'bot';
}

extension BridgedSenderExtension on Event {
  bool get isFromBridgedSender =>
      _bridgedLocalpart.hasMatch(senderId.localpart);

  bool get isMutedBridgedNotification =>
      AppSettings.muteBridgedNotifications.value && isFromBridgedSender;
}
