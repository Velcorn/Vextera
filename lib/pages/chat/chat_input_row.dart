import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/quick_switcher.dart';
import 'package:extera_next/pages/chat/recording_input_row.dart';
import 'package:extera_next/pages/chat/recording_view_model.dart';
import 'package:extera_next/pages/chat/video_note_recording_dialog.dart';
import 'package:extera_next/shortcuts/chat/paste_shortcut.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/matrix.dart';
import '../../config/app_config.dart';
import '../../config/themes.dart';
import 'chat.dart';
import 'input_bar.dart';

class ChatInputRow extends StatelessWidget {
  final ChatController controller;
  final bool enableQuickSwitcher;

  static const double height = 56.0;

  const ChatInputRow(
    this.controller, {
    super.key,
    this.enableQuickSwitcher = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showMedia = AppSettings.attachMenuMedia.value;
    final showFile = AppSettings.attachMenuFile.value;
    final showLocation =
        PlatformInfos.isMobile && AppSettings.attachMenuLocation.value;
    final showPoll = AppSettings.attachMenuPoll.value;

    final selectedTextButtonStyle = TextButton.styleFrom(
      foregroundColor: theme.colorScheme.onSurface,
    );

    return RecordingViewModel(
      builder: (context, recordingViewModel) {
        if (recordingViewModel.isRecording) {
          return RecordingInputRow(
            state: recordingViewModel,
            onSend: controller.onVoiceMessageSend,
            onVideoSend: controller.onVideoNoteSend,
          );
        }
        final input = Padding(
          padding: AppSettings.floatingInputBar.value
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: controller.selectMode
                ? <Widget>[
                    if (controller.selectedEvents.every(
                      (event) => event.status == EventStatus.error,
                    ))
                      SizedBox(
                        height: height,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: theme.colorScheme.error,
                          ),
                          onPressed: controller.deleteErrorEventsAction,
                          child: Row(
                            spacing: 4,
                            children: <Widget>[
                              const Icon(Icons.delete_forever_outlined),
                              Text(L10n.of(context).delete),
                            ],
                          ),
                        ),
                      )
                    else if (controller.selectedEvents.every(
                      (event) => !event.isState,
                    ))
                      SizedBox(
                        height: height,
                        child: TextButton(
                          style: selectedTextButtonStyle,
                          onPressed: controller.forwardEventsAction,
                          child: Row(
                            spacing: 4,
                            children: <Widget>[
                              const Icon(Icons.keyboard_arrow_left_outlined),
                              Text(L10n.of(context).forward),
                            ],
                          ),
                        ),
                      ),
                    controller.selectedEvents.length == 1
                        ? controller.selectedEvents.first
                                  .getDisplayEvent(controller.timeline!)
                                  .status
                                  .isSent
                              ? SizedBox(
                                  height: height,
                                  child: TextButton(
                                    style: selectedTextButtonStyle,
                                    onPressed: () =>
                                        controller.replyAction(null),
                                    child: Row(
                                      spacing: 4,
                                      children: <Widget>[
                                        Text(L10n.of(context).reply),
                                        const Icon(Icons.keyboard_arrow_right),
                                      ],
                                    ),
                                  ),
                                )
                              : SizedBox(
                                  height: height,
                                  child: TextButton(
                                    style: selectedTextButtonStyle,
                                    onPressed: controller.sendAgainAction,
                                    child: Row(
                                      spacing: 4,
                                      children: <Widget>[
                                        Text(L10n.of(context).tryToSendAgain),
                                        const SizedBox(width: 4),
                                        const Icon(
                                          Icons.send_outlined,
                                          size: 16,
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                        : const SizedBox.shrink(),
                  ]
                : <Widget>[
                    const SizedBox(width: 4),
                    if (showMedia || showFile || showLocation || showPoll)
                      AnimatedContainer(
                        duration: FluffyThemes.animationDuration,
                        curve: FluffyThemes.animationCurve,
                        width: controller.sendController.text.isNotEmpty
                            ? 0
                            : height,
                        height: height,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            AppConfig.borderRadius,
                          ),
                        ),
                        clipBehavior: Clip.hardEdge,
                        child: PopupMenuButton<String>(
                          useRootNavigator: false,
                          icon: const Icon(Icons.add_circle_outline),
                          iconColor: theme.colorScheme.onSurface,
                          onSelected: controller.onAddPopupMenuButtonSelected,
                          itemBuilder: (BuildContext context) =>
                              <PopupMenuEntry<String>>[
                                if (showMedia)
                                  PopupMenuItem<String>(
                                    value: 'media',
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                        foregroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child: const Icon(Icons.photo_outlined),
                                      ),
                                      title: Text(L10n.of(context).sendMedia),
                                      contentPadding: const EdgeInsets.all(0),
                                    ),
                                  ),
                                if (showFile)
                                  PopupMenuItem<String>(
                                    value: 'file',
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                        foregroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child: const Icon(
                                          Icons.attachment_outlined,
                                        ),
                                      ),
                                      title: Text(L10n.of(context).sendFile),
                                      contentPadding: const EdgeInsets.all(0),
                                    ),
                                  ),
                                if (showLocation)
                                  PopupMenuItem<String>(
                                    value: 'location',
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                        foregroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child: const Icon(
                                          Icons.gps_fixed_outlined,
                                        ),
                                      ),
                                      title: Text(
                                        L10n.of(context).shareLocation,
                                      ),
                                      contentPadding: const EdgeInsets.all(0),
                                    ),
                                  ),
                                if (showPoll)
                                  PopupMenuItem<String>(
                                    value: 'poll',
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                        foregroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child: const Icon(Icons.poll_outlined),
                                      ),
                                      title: Text(L10n.of(context).createPoll),
                                      contentPadding: const EdgeInsets.all(0),
                                    ),
                                  ),
                              ],
                        ),
                      ),
                    if (PlatformInfos.isMobile &&
                        AppSettings.showCameraButton.value)
                      AnimatedContainer(
                        duration: FluffyThemes.animationDuration,
                        curve: FluffyThemes.animationCurve,
                        width: controller.sendController.text.isNotEmpty
                            ? 0
                            : height,
                        height: height,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(),
                        clipBehavior: Clip.hardEdge,
                        child: PopupMenuButton(
                          useRootNavigator: false,
                          icon: const Icon(Icons.camera_alt_outlined),
                          onSelected: controller.onAddPopupMenuButtonSelected,
                          iconColor: theme.colorScheme.onSurface,
                          itemBuilder: (context) => [
                            PopupMenuItem<String>(
                              value: 'camera-video',
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor:
                                      theme.colorScheme.onPrimaryContainer,
                                  foregroundColor:
                                      theme.colorScheme.primaryContainer,
                                  child: const Icon(Icons.videocam_outlined),
                                ),
                                title: Text(L10n.of(context).recordAVideo),
                                contentPadding: const EdgeInsets.all(0),
                              ),
                            ),
                            PopupMenuItem<String>(
                              value: 'camera',
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor:
                                      theme.colorScheme.onPrimaryContainer,
                                  foregroundColor:
                                      theme.colorScheme.primaryContainer,
                                  child: const Icon(Icons.camera_alt_outlined),
                                ),
                                title: Text(L10n.of(context).takeAPhoto),
                                contentPadding: const EdgeInsets.all(0),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (AppSettings.showEmojiButton.value)
                      Container(
                        height: height,
                        width: height,
                        alignment: Alignment.center,
                        child: IconButton(
                          tooltip: L10n.of(context).emojis,
                          color: theme.colorScheme.onSurface,
                          icon: Icon(
                            controller.sendController.text.isEmpty
                                ? controller.showEmojiPicker
                                      ? MdiIcons.sticker
                                      : MdiIcons.stickerOutline
                                : controller.showEmojiPicker
                                ? Icons.add_reaction
                                : Icons.add_reaction_outlined,
                            key: ValueKey(controller.showEmojiPicker),
                          ),
                          onPressed: controller.emojiPickerAction,
                        ),
                      ),
                    if (Matrix.of(context).isMultiAccount &&
                        Matrix.of(context).hasComplexBundles &&
                        Matrix.of(context).currentBundle!.length > 1)
                      Container(
                        height: height,
                        width: height,
                        alignment: Alignment.center,
                        child: _ChatAccountPicker(controller),
                      ),
                    Expanded(
                      child: ChatPasteShortcut(
                        onPaste: () {
                          controller.sendImageFromClipBoard(null);
                        },
                        child: InputBar(
                          room: controller.room,
                          minLines: 1,
                          maxLines: 8,
                          keyboardType: TextInputType.multiline,
                          textInputAction:
                              AppSettings.sendOnEnter.value &&
                                  PlatformInfos.isMobile
                              ? TextInputAction.send
                              : null,
                          onSubmitted: controller.onInputBarSubmitted,
                          onSubmitImage: controller.sendImageFromClipBoard,
                          focusNode: controller.inputFocus,
                          controller: controller.sendController,
                          suggestionsVisible: controller.suggestionsVisible,
                          decoration: InputDecoration(
                            contentPadding: const EdgeInsets.only(
                              left: 6.0,
                              right: 6.0,
                              bottom: 10.0,
                              top: 0.0,
                            ),
                            counter: const SizedBox.shrink(),
                            hintText: L10n.of(context).writeAMessage,
                            hintMaxLines: 1,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            filled: false,
                          ),
                          onChanged: controller.onInputBarChanged,
                        ),
                      ),
                    ),
                    Container(
                      height: height,
                      width: height,
                      alignment: Alignment.center,
                      child:
                          PlatformInfos.platformCanRecord &&
                              controller.sendController.text.isEmpty
                          ? IconButton(
                              tooltip:
                                  recordingViewModel.recordingMode ==
                                      RecordingMode.video
                                  ? L10n.of(context).videoNote
                                  : L10n.of(context).voiceMessage,
                              onPressed: () {
                                if (!PlatformInfos.isMobile) {
                                  recordingViewModel.startRecording(
                                    controller.room,
                                  );
                                  return;
                                }
                                // On tap: show tip and toggle mode if video notes enabled
                                final videoNotesEnabled =
                                    AppSettings.enableVideoNotes.value;
                                if (videoNotesEnabled) {
                                  final newMode =
                                      recordingViewModel.recordingMode ==
                                          RecordingMode.audio
                                      ? RecordingMode.video
                                      : RecordingMode.audio;
                                  recordingViewModel.setRecordingMode(newMode);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      margin: const EdgeInsets.only(
                                        bottom: height + 16,
                                        left: 16,
                                        right: 16,
                                        top: 16,
                                      ),
                                      showCloseIcon: true,
                                      content: Text(
                                        newMode == RecordingMode.video
                                            ? L10n.of(
                                                context,
                                              ).longPressToRecordVideoNote
                                            : L10n.of(
                                                context,
                                              ).longPressToRecordVoiceMessage,
                                      ),
                                    ),
                                  );
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      margin: const EdgeInsets.only(
                                        bottom: height + 16,
                                        left: 16,
                                        right: 16,
                                        top: 16,
                                      ),
                                      showCloseIcon: true,
                                      content: Text(
                                        L10n.of(
                                          context,
                                        ).longPressToRecordVoiceMessage,
                                      ),
                                    ),
                                  );
                                }
                              },
                              onLongPress: !PlatformInfos.isMobile
                                  ? null
                                  : () {
                                      if (recordingViewModel.recordingMode ==
                                          RecordingMode.video) {
                                        // Open full-screen video note dialog
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            fullscreenDialog: true,
                                            builder: (_) =>
                                                VideoNoteRecordingDialog(
                                                  room: controller.room,
                                                  onVideoSend: controller
                                                      .onVideoNoteSend,
                                                ),
                                          ),
                                        );
                                      } else {
                                        recordingViewModel.startRecording(
                                          controller.room,
                                        );
                                      }
                                    },
                              style: IconButton.styleFrom(
                                foregroundColor: theme.colorScheme.primary,
                              ),
                              icon: Icon(
                                recordingViewModel.recordingMode ==
                                        RecordingMode.video
                                    ? Icons.camera_alt
                                    : Icons.mic,
                              ),
                            )
                          : IconButton(
                              tooltip: L10n.of(context).send,
                              onPressed: controller.send,
                              style: IconButton.styleFrom(
                                foregroundColor: theme.colorScheme.primary,
                              ),
                              icon: const Icon(Icons.send),
                            ),
                    ),
                    // const SizedBox(width: 4),
                  ],
          ),
        );
        return enableQuickSwitcher
            ? QuickSwitcherSwipe(room: controller.room, child: input)
            : input;
      },
    );
  }
}

class _ChatAccountPicker extends StatelessWidget {
  final ChatController controller;

  const _ChatAccountPicker(this.controller);

  void _popupMenuButtonSelected(String mxid, BuildContext context) {
    final client = Matrix.of(
      context,
    ).currentBundle!.firstWhere((cl) => cl!.userID == mxid, orElse: () => null);
    if (client == null) {
      Logs().w('Attempted to switch to a non-existing client $mxid');
      return;
    }
    controller.setSendingClient(client);
  }

  @override
  Widget build(BuildContext context) {
    final clients = controller.currentRoomBundle;
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: FutureBuilder<Profile>(
        future: controller.sendingClient.fetchOwnProfile(),
        builder: (context, snapshot) => PopupMenuButton<String>(
          useRootNavigator: false,
          onSelected: (mxid) => _popupMenuButtonSelected(mxid, context),
          itemBuilder: (BuildContext context) => clients
              .map(
                (client) => PopupMenuItem<String>(
                  value: client!.userID,
                  child: FutureBuilder<Profile>(
                    future: client.fetchOwnProfile(),
                    builder: (context, snapshot) => ListTile(
                      leading: Avatar(
                        mxContent: snapshot.data?.avatarUrl,
                        name:
                            snapshot.data?.displayName ??
                            client.userID!.localpart,
                        size: 20,
                      ),
                      title: Text(snapshot.data?.displayName ?? client.userID!),
                      contentPadding: const EdgeInsets.all(0),
                    ),
                  ),
                ),
              )
              .toList(),
          child: Avatar(
            mxContent: snapshot.data?.avatarUrl,
            name:
                snapshot.data?.displayName ??
                Matrix.of(context).client.userID!.localpart,
            size: 20,
          ),
        ),
      ),
    );
  }
}
