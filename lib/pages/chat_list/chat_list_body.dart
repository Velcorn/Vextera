import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_list/chat_list.dart';
import 'package:extera_next/pages/chat_list/chat_list_item.dart';
import 'package:extera_next/pages/chat_list/chat_list_legacy_header.dart';
import 'package:extera_next/pages/chat_list/dummy_chat_list_item.dart';
import 'package:extera_next/pages/chat_list/people_view.dart';
import 'package:extera_next/pages/chat_list/search_title.dart';
import 'package:extera_next/pages/chat_list/space_view.dart';
import 'package:extera_next/pages/chat_list/status_msg_list.dart';
import 'package:extera_next/shortcuts/chat_list/chat_list_shortcuts.dart';
import 'package:extera_next/utils/show_profile.dart';
import 'package:extera_next/utils/stream_extension.dart';
import 'package:extera_next/widgets/adaptive_dialogs/public_room_dialog.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/mini_audio_player.dart';
import 'package:extera_next/widgets/segmented_button/segmented_button.dart';
import '../../config/themes.dart';
import '../../widgets/matrix.dart';
import 'chat_list_header.dart';

class ChatListViewBody extends StatelessWidget {
  final ChatListController controller;

  const ChatListViewBody(this.controller, {super.key});

  void _cycleChat(List<Room> rooms, Client client, {required int step}) {
    if (rooms.isEmpty) return;
    final current = rooms.indexWhere(
      (room) => room.id == controller.activeChat && room.client == client,
    );
    final index = current == -1
        ? (step > 0 ? 0 : rooms.length - 1)
        : (current + step) % rooms.length;
    controller.onChatTap(rooms[index]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final client = Matrix.of(context).client;
    final activeSpace = controller.activeSpaceId;
    if (activeSpace != null) {
      return SpaceView(
        key: ValueKey(activeSpace),
        spaceId: activeSpace,
        onBack: controller.clearActiveSpace,
        onChatTab: (room) => controller.onChatTap(room),
        onChatContext: (room, context) =>
            controller.chatContextAction(room, context),
        activeChat: controller.activeChat,
        toParentSpace: controller.setActiveSpace,
      );
    }
    if (controller.activeFilter == .people) {
      return PeopleView(
        onBack: () => controller.activeFilter =
            AppSettings.separateChatTypes.value ? .messages : .allChats,
        onChatTap: (room) => controller.onChatTap(room),
        chatListController: controller,
      );
    }

    final publicRooms = controller.roomSearchResult?.chunk
        .where((room) => room.roomType != 'm.space')
        .toList();
    final publicSpaces = controller.roomSearchResult?.chunk
        .where((room) => room.roomType == 'm.space')
        .toList();
    final userSearchResult = controller.userSearchResult;
    final hasPublicRooms = publicRooms?.isNotEmpty ?? false;
    final hasPublicSpaces = publicSpaces?.isNotEmpty ?? false;
    final hasUsers = userSearchResult?.results.isNotEmpty ?? false;
    final searchResultClient = controller.searchResultClient ?? client;
    const dummyChatCount = 4;
    final filter = controller.searchController.text.toLowerCase();

    return StreamBuilder(
      key: ValueKey(client.userID.toString()),
      stream: client.onSync.stream
          .where((s) => s.hasRoomUpdate)
          .rateLimit(const Duration(seconds: 1)),
      builder: (context, _) {
        final rooms = controller.filteredRooms;

        return ChatListShortcuts(
          onPreviousChat: () => _cycleChat(rooms, client, step: -1),
          onNextChat: () => _cycleChat(rooms, client, step: 1),
          child: SafeArea(
            child: CustomScrollView(
              controller: controller.scrollController,
              slivers: [
                if (controller.useLegacyAppBar)
                  ChatListLegacyHeader(controller: controller)
                else
                  ChatListHeader(controller: controller),
                SliverList(
                  delegate: SliverChildListDelegate([
                    if (controller.isSearchMode) ...[
                      if (hasPublicRooms)
                        Padding(
                          padding: const .all(8),
                          child: SearchTitle(
                            title: L10n.of(context).publicRooms,
                            icon: const Icon(Icons.explore_outlined),
                          ),
                        ),
                      PublicRoomsHorizontalList(
                        publicRooms: publicRooms,
                        client: searchResultClient,
                      ),
                      if (hasPublicSpaces)
                        Padding(
                          padding: const .all(8),
                          child: SearchTitle(
                            title: L10n.of(context).publicSpaces,
                            icon: const Icon(Icons.workspaces_outlined),
                          ),
                        ),
                      PublicRoomsHorizontalList(
                        publicRooms: publicSpaces,
                        client: searchResultClient,
                      ),
                      if (hasUsers)
                        Padding(
                          padding: const .all(8),
                          child: SearchTitle(
                            title: L10n.of(context).users,
                            icon: const Icon(Icons.group_outlined),
                          ),
                        ),
                      AnimatedContainer(
                        clipBehavior: Clip.hardEdge,
                        decoration: const BoxDecoration(),
                        height:
                            userSearchResult == null ||
                                userSearchResult.results.isEmpty
                            ? 0
                            : 106,
                        duration: FluffyThemes.animationDuration,
                        curve: FluffyThemes.animationCurve,
                        child: userSearchResult == null
                            ? null
                            : ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: userSearchResult.results.length,
                                itemBuilder: (context, i) => _SearchItem(
                                  client: searchResultClient,
                                  title:
                                      userSearchResult.results[i].displayName ??
                                      userSearchResult
                                          .results[i]
                                          .userId
                                          .localpart ??
                                      L10n.of(context).unknownDevice,
                                  avatar: userSearchResult.results[i].avatarUrl,
                                  onPressed: () => showProfile(
                                    context: context,
                                    profile: userSearchResult.results[i],
                                  ),
                                ),
                              ),
                      ),
                    ],
                    if (!controller.isSearchMode &&
                        AppSettings.showPresences.value)
                      GestureDetector(
                        onLongPress: () => controller.dismissStatusList(),
                        child: StatusMessageList(
                          onStatusEdit: controller.setStatus,
                        ),
                      ),
                    if (!FluffyThemes.isColumnMode(context)) ...[
                      const MiniAudioPlayer(),
                    ],
                    if (!controller.isSearchMode &&
                        controller.roomTags.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: ExpressiveSegmentedButton<String>(
                          expanded: true,
                          segments: [
                            ExpressiveButtonSegment(
                              value: '',
                              label: Text(L10n.of(context).all),
                            ),
                            ...controller.roomTags.keys.map(
                              (tag) => ExpressiveButtonSegment(
                                value: tag,
                                label: Text(tag.replaceFirst('u.', '')),
                              ),
                            ),
                          ],
                          selected: controller.activeFilter == .tag
                              ? controller.activeTag ?? ''
                              : '',
                          onSelectionChanged: (value) => value.isEmpty
                              ? controller.setActiveFilter(
                                  AppSettings.separateChatTypes.value
                                      ? .messages
                                      : .allChats,
                                )
                              : controller.setActiveFilter(.tag, value),
                        ),
                      ),
                    if (controller.isSearchMode &&
                        (hasPublicRooms || hasPublicSpaces || hasUsers))
                      Padding(
                        padding: const .all(8),
                        child: SearchTitle(
                          title: L10n.of(context).chats,
                          icon: const Icon(Icons.forum_outlined),
                        ),
                      ),
                    if (client.prevBatch != null &&
                        rooms.isEmpty &&
                        !controller.isSearchMode) ...[
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              const Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  DummyChatListItem(
                                    opacity: 0.5,
                                    animate: false,
                                  ),
                                  DummyChatListItem(
                                    opacity: 0.3,
                                    animate: false,
                                  ),
                                ],
                              ),
                              Icon(
                                CupertinoIcons.chat_bubble_text_fill,
                                size: 128,
                                color: theme.colorScheme.secondary,
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Text(
                              client.rooms.isEmpty
                                  ? L10n.of(context).noChatsFoundHere
                                  : L10n.of(context).noMoreChatsFound,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 18,
                                color: theme.colorScheme.secondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ]),
                ),
                if (client.prevBatch == null)
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => DummyChatListItem(
                        opacity: (dummyChatCount - i) / dummyChatCount,
                        animate: true,
                      ),
                      childCount: dummyChatCount,
                    ),
                  ),
                if (client.prevBatch != null)
                  SliverList.builder(
                    itemCount: rooms.length,
                    itemBuilder: (BuildContext context, int i) {
                      final room = rooms[i];
                      final space = controller.spaceDelegateCandidates[room.id];
                      return ChatListItem(
                        room,
                        space: space,
                        key: Key(
                          'chat_list_item_${room.client.clientName}_${room.id}',
                        ),
                        filter: filter,
                        onTap: () => controller.onChatTap(room),
                        onLongPress: (context) =>
                            controller.chatContextAction(room, context, space),
                        activeChat:
                            controller.activeChat == room.id &&
                            room.client == Matrix.of(context).client,
                      );
                    },
                  ),
                SliverToBoxAdapter(child: const SizedBox(height: 172)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PublicRoomsHorizontalList extends StatelessWidget {
  const PublicRoomsHorizontalList({
    super.key,
    required this.publicRooms,
    required this.client,
  });

  final List<PublishedRoomsChunk>? publicRooms;
  final Client client;

  @override
  Widget build(BuildContext context) {
    final publicRooms = this.publicRooms;
    return AnimatedContainer(
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(),
      height: publicRooms == null || publicRooms.isEmpty ? 0 : 106,
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      child: publicRooms == null
          ? null
          : ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: publicRooms.length,
              itemBuilder: (context, i) => _SearchItem(
                client: client,
                title:
                    publicRooms[i].name ??
                    publicRooms[i].canonicalAlias?.localpart ??
                    L10n.of(context).group,
                avatar: publicRooms[i].avatarUrl,
                onPressed: () => showAdaptiveDialog(
                  context: context,
                  useRootNavigator: false,
                  builder: (c) => PublicRoomDialog(
                    roomAlias:
                        publicRooms[i].canonicalAlias ?? publicRooms[i].roomId,
                    chunk: publicRooms[i],
                  ),
                ),
              ),
            ),
    );
  }
}

class _SearchItem extends StatelessWidget {
  final String title;
  final Uri? avatar;
  final Client client;
  final void Function() onPressed;

  const _SearchItem({
    required this.title,
    this.avatar,
    required this.client,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onPressed,
    child: SizedBox(
      width: 84,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Avatar(mxContent: avatar, name: title, client: client),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              title,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    ),
  );
}
