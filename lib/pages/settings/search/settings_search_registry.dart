import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/events/read_receipt_style.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/theme_builder.dart';

class SettingsSearchEntry {
  final String route;
  final String anchor;
  final String title;
  final String subtitle;
  final bool Function(BuildContext)? visible;

  const SettingsSearchEntry(
    this.route,
    this.anchor,
    this.title,
    this.subtitle, {
    this.visible,
  });

  Uri get location =>
      Uri(path: '/rooms/settings/$route', queryParameters: {'setting': anchor});

  bool matches(BuildContext context, List<String> words) {
    final text = '$title $subtitle'.toLowerCase();
    return words.every(text.contains) && (visible?.call(context) ?? true);
  }
}

bool _mobile(BuildContext context) => PlatformInfos.isMobile;
bool _android(BuildContext context) => PlatformInfos.isAndroid;
bool _multipleAccounts(BuildContext context) =>
    Matrix.of(context).isMultiAccount;
bool _showsLegacyAppBar(BuildContext context) =>
    !AppSettings.bottomNavigationActions.value;
bool _showsDarkThemes(BuildContext context) =>
    ThemeController.of(context).themeMode != ThemeMode.light;
bool _bubbleLayout(BuildContext context) =>
    AppSettings.messageStyle.value != 'modern';
bool _appLockAvailable(BuildContext context) =>
    _mobile(context) && Matrix.of(context).client.encryption != null;

List<SettingsSearchEntry> settingsSearchEntries(BuildContext context) {
  final l10n = L10n.of(context);
  final homeserver = Matrix.of(context).client.userID?.domain;
  final aboutHomeserver = homeserver == null
      ? l10n.homeserver
      : l10n.aboutHomeserver(homeserver);
  return [
    SettingsSearchEntry(
      'style',
      'pureBlack',
      l10n.pureBlackToggle,
      l10n.changeTheme,
      visible: _showsDarkThemes,
    ),
    SettingsSearchEntry(
      'style',
      'dracula',
      l10n.draculaTheme,
      l10n.draculaThemeDesc,
    ),
    SettingsSearchEntry(
      'style',
      'showSeconds',
      l10n.showSeconds,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'twemojiFont',
      l10n.useTwemoji,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'floatingInputBar',
      l10n.floatingInputBar,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'enableChatFrostedGlass',
      l10n.enableChatFrostedGlass,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'systemFont',
      l10n.systemFont,
      l10n.changeTheme,
      visible: _android,
    ),
    SettingsSearchEntry('style', 'theme', l10n.theme, l10n.changeTheme),
    SettingsSearchEntry(
      'style',
      'colorPalette',
      l10n.colorPalette,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'songColors',
      l10n.songColors,
      l10n.songColorsDesc,
      visible: _android,
    ),
    SettingsSearchEntry(
      'style',
      'avatarBorderRadius',
      l10n.avatarBorderRadius,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'messageLayout',
      l10n.messageLayout,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'bubbleSide',
      l10n.bubbleSide,
      l10n.changeTheme,
      visible: _bubbleLayout,
    ),
    SettingsSearchEntry(
      'style',
      'readReceiptsStyle',
      l10n.readReceiptsStyle,
      l10n.changeTheme,
      visible: _bubbleLayout,
    ),
    SettingsSearchEntry(
      'style',
      'groupReceiptAvatars',
      l10n.groupReceiptAvatars,
      l10n.changeTheme,
      visible: (_) => currentReadReceiptStyle == ReadReceiptStyle.avatars,
    ),
    SettingsSearchEntry(
      'style',
      'wallpaper',
      l10n.setWallpaper,
      l10n.changeTheme,
    ),
    SettingsSearchEntry('style', 'fontSize', l10n.fontSize, l10n.changeTheme),
    SettingsSearchEntry(
      'style',
      'stickerScale',
      l10n.stickerScale,
      l10n.changeTheme,
    ),
    SettingsSearchEntry('style', 'uiFont', l10n.uiFont, l10n.changeTheme),
    SettingsSearchEntry(
      'style',
      'uiFontFallback',
      l10n.uiFontFallback,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'monospaceFont',
      l10n.monospaceFont,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'style',
      'monospaceFontFallback',
      l10n.monospaceFontFallback,
      l10n.changeTheme,
    ),
    SettingsSearchEntry('style', 'chatFont', l10n.chatFont, l10n.changeTheme),
    SettingsSearchEntry(
      'style',
      'chatFontFallback',
      l10n.chatFontFallback,
      l10n.changeTheme,
    ),
    SettingsSearchEntry(
      'chat',
      'renderHtml',
      l10n.formattedMessages,
      l10n.formattedMessagesDescription,
    ),
    SettingsSearchEntry(
      'chat',
      'hideMemberChangesInPublicChats',
      l10n.hideMemberChangesInPublicChats,
      l10n.hideMemberChangesInPublicChatsBody,
    ),
    SettingsSearchEntry(
      'chat',
      'hideRedactedEvents',
      l10n.hideRedactedMessages,
      l10n.hideRedactedMessagesBody,
    ),
    SettingsSearchEntry(
      'chat',
      'autoLoadMedia',
      l10n.autoLoadMedia,
      l10n.autoLoadMediaLong,
    ),
    SettingsSearchEntry(
      'chat',
      'showCameraButton',
      l10n.showCameraButton,
      l10n.showCameraButtonDesc,
      visible: _mobile,
    ),
    SettingsSearchEntry(
      'chat',
      'showEmojiButton',
      l10n.showEmojiButton,
      l10n.showEmojiButtonDesc,
    ),
    SettingsSearchEntry(
      'chat',
      'attachmentMenu',
      l10n.attachmentMenu,
      l10n.attachmentMenuDesc,
    ),
    SettingsSearchEntry(
      'chat',
      'attachMenuMedia',
      l10n.sendMedia,
      l10n.attachmentMenu,
    ),
    SettingsSearchEntry(
      'chat',
      'attachMenuFile',
      l10n.sendFile,
      l10n.attachmentMenu,
    ),
    SettingsSearchEntry(
      'chat',
      'attachMenuLocation',
      l10n.shareLocation,
      l10n.attachmentMenu,
      visible: _mobile,
    ),
    SettingsSearchEntry(
      'chat',
      'attachMenuPoll',
      l10n.createPoll,
      l10n.attachmentMenu,
    ),
    SettingsSearchEntry(
      'chat',
      'galleryApp',
      l10n.galleryApp,
      l10n.attachmentMenu,
      visible: _android,
    ),
    SettingsSearchEntry(
      'chat',
      'hideUnknownEvents',
      l10n.hideInvalidOrUnknownMessageFormats,
      l10n.chat,
    ),
    SettingsSearchEntry(
      'chat',
      'autoplayImages',
      l10n.autoplayImages,
      l10n.chat,
      visible: _mobile,
    ),
    SettingsSearchEntry('chat', 'sendOnEnter', l10n.sendOnEnter, l10n.chat),
    SettingsSearchEntry(
      'chat',
      'swipeRightToLeftToReply',
      l10n.swipeRightToLeftToReply,
      l10n.chat,
    ),
    SettingsSearchEntry(
      'chat',
      'messageTranslation',
      l10n.messageTranslations,
      l10n.chat,
    ),
    SettingsSearchEntry('chat', 'latexMath', l10n.latexMath, l10n.chat),
    SettingsSearchEntry(
      'chat',
      'enableVideoNotes',
      l10n.enableVideoNotes,
      l10n.chat,
      visible: _mobile,
    ),
    SettingsSearchEntry(
      'chat',
      'useExperimentalGalleries',
      l10n.useExperimentalGalleries,
      l10n.useExperimentalGalleriesDescription,
    ),
    SettingsSearchEntry(
      'chat',
      'quickAction',
      l10n.quickAction,
      l10n.quickActionDescription,
    ),
    SettingsSearchEntry(
      'chat',
      'customEmojisAndStickers',
      l10n.customEmojisAndStickers,
      l10n.chat,
    ),
    SettingsSearchEntry(
      'navigation',
      'useLegacyChatListAppBar',
      l10n.useLegacyAppBar,
      l10n.navigationAndLayout,
      visible: _showsLegacyAppBar,
    ),
    SettingsSearchEntry(
      'navigation',
      'useLegacyNavBar',
      l10n.useLegacyNavBar,
      l10n.navigationAndLayout,
    ),
    SettingsSearchEntry(
      'navigation',
      'bottomNavigationActions',
      l10n.bottomNavigationActions,
      l10n.bottomNavigationActionsDesc,
    ),
    SettingsSearchEntry(
      'navigation',
      'enableAppBarCenterTitle',
      l10n.enableAppBarCenterTitle,
      l10n.navigationAndLayout,
    ),
    SettingsSearchEntry(
      'navigation',
      'showPresences',
      l10n.presencesToggle,
      l10n.navigationAndLayout,
    ),
    SettingsSearchEntry(
      'navigation',
      'separateChatTypes',
      l10n.separateChatTypes,
      l10n.navigationAndLayout,
    ),
    SettingsSearchEntry(
      'navigation',
      'showSpaceRoomsInGlobalList',
      l10n.showSpaceRoomsInGlobalList,
      l10n.navigationAndLayout,
    ),
    SettingsSearchEntry(
      'navigation',
      'startInUnread',
      l10n.startInUnread,
      l10n.navigationAndLayout,
    ),
    SettingsSearchEntry(
      'navigation',
      'hideEmptyUnreadTab',
      l10n.hideEmptyUnreadTab,
      l10n.navigationAndLayout,
    ),
    SettingsSearchEntry(
      'navigation',
      'unifiedChatList',
      l10n.unifiedChatList,
      l10n.navigationAndLayout,
      visible: _multipleAccounts,
    ),
    SettingsSearchEntry(
      'navigation',
      'displayNavigationRail',
      l10n.displayNavigationRail,
      l10n.navigationAndLayout,
      visible: _mobile,
    ),
    SettingsSearchEntry(
      'navigation',
      'enablePeopleTab',
      l10n.enablePeopleTab,
      l10n.navigationAndLayout,
    ),
    SettingsSearchEntry(
      'calls',
      'experimentalLiveKit',
      l10n.elementCallLiveKit,
      l10n.calls,
    ),
    SettingsSearchEntry(
      'calls',
      'ringtone',
      l10n.ringtone,
      l10n.ringtoneDescription,
    ),
    SettingsSearchEntry(
      'notifications',
      'muteBridgedNotifications',
      l10n.muteBridgedNotifications,
      l10n.muteBridgedNotificationsDescription,
    ),
    SettingsSearchEntry(
      'notifications',
      'notificationDevices',
      l10n.devices,
      l10n.notifications,
    ),
    SettingsSearchEntry(
      'security',
      'useSoftIgnores',
      l10n.useSoftIgnores,
      l10n.useSoftIgnoresDescription,
    ),
    SettingsSearchEntry(
      'security',
      'hideAvatarsInInvites',
      l10n.hideAvatarsInInvites,
      l10n.hideAvatarsInInvitesDescription,
    ),
    SettingsSearchEntry(
      'security',
      'incomingCallsOnLockScreen',
      l10n.incomingCallsOnLockScreenTitle,
      l10n.incomingCallsOnLockScreenSubtitle,
      visible: _mobile,
    ),
    SettingsSearchEntry(
      'security',
      'cleanExif',
      l10n.cleanExif,
      l10n.cleanExifDescription,
    ),
    SettingsSearchEntry(
      'security',
      'doNotSendIfCantClean',
      l10n.doNotSendIfCantClean,
      l10n.doNotSendIfCantCleanDescription,
    ),
    SettingsSearchEntry(
      'security',
      'sendTypingNotifications',
      l10n.sendTypingNotifications,
      l10n.sendTypingNotificationsDescription,
    ),
    SettingsSearchEntry(
      'security',
      'sendPublicReadReceipts',
      l10n.sendReadReceipts,
      l10n.sendReadReceiptsDescription,
    ),
    SettingsSearchEntry(
      'security',
      'autoMarkUnavailable',
      l10n.autoMarkUnavailable,
      l10n.autoMarkUnavailableDescription,
    ),
    SettingsSearchEntry(
      'security',
      'blockedUsers',
      l10n.blockedUsers,
      l10n.security,
    ),
    SettingsSearchEntry(
      'security',
      'softIgnoredUsers',
      l10n.softIgnoredUsers,
      l10n.security,
    ),
    SettingsSearchEntry(
      'security',
      'activityPrivacy',
      l10n.activityPrivacy,
      l10n.security,
    ),
    SettingsSearchEntry(
      'security',
      'appLock',
      l10n.appLock,
      l10n.appLockDescription,
      visible: _appLockAvailable,
    ),
    SettingsSearchEntry('security', 'dehydrate', l10n.dehydrate, l10n.security),
    SettingsSearchEntry(
      'security',
      'deleteAccount',
      l10n.deleteAccount,
      l10n.security,
    ),
    SettingsSearchEntry(
      'security/activity',
      'richPresenceEnabled',
      l10n.shareActivity,
      l10n.shareActivityDescription,
    ),
    SettingsSearchEntry(
      'security/activity',
      'richPresenceDefaultAllow',
      l10n.richPresenceDefaultAllowNew,
      l10n.richPresenceDefaultAllowDescription,
    ),
    SettingsSearchEntry(
      'ringtone',
      'chooseRingtone',
      l10n.chooseRingtone,
      l10n.ringtone,
    ),
    SettingsSearchEntry(
      'ringtone',
      'systemRingtone',
      l10n.systemRingtone,
      l10n.ringtone,
      visible: _mobile,
    ),
    SettingsSearchEntry('devices', 'devices', l10n.devices, l10n.devices),
    SettingsSearchEntry(
      'homeserver',
      'homeserver',
      aboutHomeserver,
      aboutHomeserver,
    ),
  ];
}
