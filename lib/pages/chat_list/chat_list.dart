import 'dart:async';

import 'package:extera_next/utils/matrix_sdk_extensions/local_room_name_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/msc4584_soft_ignore.dart';
import 'package:flutter/services.dart';

import 'package:app_links/app_links.dart';
import 'package:cross_file/cross_file.dart';
import 'package:flutter_shortcuts_new/flutter_shortcuts_new.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' as sdk;
import 'package:matrix/matrix.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_list/chat_list_view.dart';
import 'package:extera_next/pages/chat_list/invite_dialog.dart';
import 'package:extera_next/utils/adaptive_bottom_sheet.dart';
import 'package:extera_next/utils/check_updates.dart';
import 'package:extera_next/utils/localized_exception_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:extera_next/utils/membership_extension.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/utils/privacy_options.dart';
import 'package:extera_next/utils/set_own_status.dart';
import 'package:extera_next/utils/show_scaffold_dialog.dart';
import 'package:extera_next/utils/show_update_snackbar.dart';
import 'package:extera_next/widgets/adaptive_dialogs/show_account_chooser_dialog.dart';
import 'package:extera_next/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:extera_next/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:extera_next/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/future_loading_dialog.dart';
import 'package:extera_next/widgets/future_loading_snackbar.dart';
import 'package:extera_next/widgets/share_scaffold_dialog.dart';
import '../../../utils/account_bundles.dart';
import '../../config/app_settings.dart';
import '../../utils/url_launcher.dart';
import '../../widgets/matrix.dart';

enum PopupMenuAction {
  settings,
  invite,
  newGroup,
  newSpace,
  setStatus,
  archive,
}

enum ActiveFilter { allChats, messages, groups, unread, spaces, people, tag }

extension LocalizedActiveFilter on ActiveFilter {
  String toLocalizedString(BuildContext context) {
    switch (this) {
      case ActiveFilter.allChats:
        return L10n.of(context).all;
      case ActiveFilter.messages:
        return L10n.of(context).messages;
      case ActiveFilter.unread:
        return L10n.of(context).unread;
      case ActiveFilter.groups:
        return L10n.of(context).groups;
      case ActiveFilter.spaces:
        return L10n.of(context).spaces;
      case ActiveFilter.people:
        return L10n.of(context).people;
      case ActiveFilter.tag:
        throw 'Tags should not directly be displayed!';
    }
  }

  IconData toIconData(bool outline) {
    switch (this) {
      case .allChats:
        return outline ? Icons.home_outlined : Icons.home;
      case .messages:
        return outline ? Icons.chat_bubble_outline : Icons.chat_bubble;
      case .unread:
        return outline ? Icons.chat_outlined : Icons.chat_rounded;
      case .groups:
        return outline ? Icons.people_outline : Icons.people;
      case .spaces:
        return outline ? Icons.grid_view_outlined : Icons.grid_view_sharp;
      case .people:
        return outline ? Icons.people_alt_outlined : Icons.people_alt;
      case .tag:
        return outline ? Icons.bookmark_outline : Icons.bookmark;
    }
  }
}

class ChatList extends StatefulWidget {
  static BuildContext? contextForVoip;
  final String? activeChat;
  final bool displayNavigationRail;

  const ChatList({
    super.key,
    required this.activeChat,
    this.displayNavigationRail = false,
  });

  @override
  ChatListController createState() => ChatListController();
}

class ChatListController extends State<ChatList>
    with TickerProviderStateMixin, RouteAware {
  StreamSubscription? _intentDataStreamSubscription;

  StreamSubscription? _intentFileStreamSubscription;

  StreamSubscription? _intentUriStreamSubscription;

  static ActiveFilter get _defaultFilter => AppSettings.separateChatTypes.value
      ? ActiveFilter.messages
      : ActiveFilter.allChats;

  ActiveFilter activeFilter = _defaultFilter;
  bool _startupFilterPending = false;
  bool? _wasUnreadTabVisible;

  Iterable<Room> get _visibleRooms => visibleClients
      .expand((client) => client.rooms)
      .where(filterSoftIgnoredRooms);

  Iterable<Room> get unreadRooms =>
      _visibleRooms.where((room) => room.isUnread);

  bool get showUnreadTab =>
      !AppSettings.hideEmptyUnreadTab.value ||
      _visibleRooms.any((room) => room.isUnreadOrInvited);

  void _fallbackFromEmptyUnread() {
    if (activeFilter != .unread || showUnreadTab) return;
    activeFilter = _defaultFilter;
    _cachedFilteredRooms = null;
  }

  String? _activeSpaceId;
  String? get activeSpaceId => _activeSpaceId;
  String? activeTag;

  void setActiveSpace(String spaceId) async {
    _startupFilterPending = false;
    final client = Matrix.of(context).client;
    final room = client.getRoomById(spaceId);
    if (room == null) return;
    await room.postLoad();
    if (!mounted || Matrix.of(context).client != client) return;

    setState(() {
      _cachedFilteredRooms = null;
      _activeSpaceId = spaceId;
    });
  }

  void clearActiveSpace() => setState(() {
    _cachedFilteredRooms = null;
    _activeSpaceId = null;
  });

  void onChatTap(Room room) async {
    _startupFilterPending = false;
    final matrix = Matrix.of(context);
    // room routes resolve against the active client
    if (room.client != matrix.client) {
      setState(() {
        _cachedSpaces = null;
        _cachedSpacesIds = null;
        _activeSpaceId = null;
        matrix.setActiveClient(room.client);
      });
    }
    if (room.membership == Membership.invite) {
      if (room.isSpace) {
        // For spaces, keep the old behavior since they can't be opened as chat
        await showAdaptiveBottomSheet(
          context: context,
          builder: (context) => InviteDialog(room),
        );
        return;
      }
      context.go('/rooms/${room.id}');
      return;
    }

    // Banned rooms report Membership.leave on room level; check ban first.
    if (room.isBanned) {
      if (room.isSpace) {
        setActiveSpace(room.id);
        return;
      }
      context.go('/rooms/${room.id}');
      return;
    }

    if (room.membership == Membership.leave) {
      context.go('/rooms/archive/${room.id}');
      return;
    }

    if (room.isSpace) {
      setActiveSpace(room.id);
      return;
    }

    context.go('/rooms/${room.id}');
  }

  bool Function(Room) getRoomFilterByActiveFilter(ActiveFilter activeFilter) {
    switch (activeFilter) {
      case .allChats:
        return (room) =>
            !room.isSpace &&
            (AppSettings.showSpaceRoomsInGlobalList.value ||
                room.spaceParents
                    .where((space) => spacesIds.contains(space.roomId))
                    .isEmpty);
      case .messages:
        return (room) =>
            !room.isSpace &&
            room.isDirectChat &&
            (AppSettings.showSpaceRoomsInGlobalList.value ||
                room.spaceParents
                    .where((space) => spacesIds.contains(space.roomId))
                    .isEmpty);
      case .groups:
        return (room) =>
            !room.isSpace &&
            !room.isDirectChat &&
            (AppSettings.showSpaceRoomsInGlobalList.value ||
                room.spaceParents
                    .where((space) => spacesIds.contains(space.roomId))
                    .isEmpty);
      case .unread:
        return (room) => room.isUnreadOrInvited;
      case .spaces:
        return (room) => room.isSpace;
      case .people:
        return (room) => false;
      case .tag:
        return (room) => room.tags.keys.contains(activeTag);
    }
  }

  List<Room>? _cachedFilteredRooms;

  bool get showAllAccounts => Matrix.of(context).showAllChatListAccounts;

  List<Client> get visibleClients => Matrix.of(context).chatListClients;

  static int _compareRoomsAcrossAccounts(Room a, Room b) {
    final aInvite = a.membership == Membership.invite;
    final bInvite = b.membership == Membership.invite;
    if (aInvite != bInvite) return aInvite ? -1 : 1;
    if (a.isFavourite != b.isFavourite) return a.isFavourite ? -1 : 1;
    return b.latestEventReceivedTime.compareTo(a.latestEventReceivedTime);
  }

  List<Room> get filteredRooms {
    if (_cachedFilteredRooms != null) return _cachedFilteredRooms!;
    final filter = getRoomFilterByActiveFilter(activeFilter);
    final clients = visibleClients;
    final rooms = clients
        .expand((c) => c.rooms.where(filter))
        .where(filterSoftIgnoredRooms)
        .toList();
    // single account keeps the sdk's own sort order
    if (clients.length > 1) rooms.sort(_compareRoomsAcrossAccounts);
    return _cachedFilteredRooms = rooms;
  }

  Map<String, int> roomTags = {};

  StreamSubscription<SyncUpdate>? _onRoomTagUpdate;
  late final Listenable _activeClientChanges;

  void _updateRoomTags([_]) {
    roomTags.clear();
    for (final room in Matrix.of(context).client.rooms) {
      for (final tag in room.tags.keys) {
        if (tag.startsWith('u.')) roomTags[tag] = (roomTags[tag] ?? 0) + 1;
      }
    }
    if (!mounted) return;
    setState(() {
      _cachedFilteredRooms = null;
      if (activeTag != null && !roomTags.keys.contains(activeTag)) {
        activeTag = null;
        activeFilter = AppSettings.separateChatTypes.value
            ? .messages
            : .allChats;
      }
    });
  }

  bool isSearchMode = false;
  Future<QueryPublicRoomsResponse>? publicRoomsResponse;
  String? searchServer;
  Timer? _coolDown;
  SearchUserDirectoryResponse? userSearchResult;
  QueryPublicRoomsResponse? roomSearchResult;
  Client? searchResultClient;

  bool isSearching = false;
  static const String _serverStoreNamespace = 'im.fluffychat.search.server';

  void setServer() async {
    final newServer = await showTextInputDialog(
      useRootNavigator: false,
      title: L10n.of(context).changeTheHomeserver,
      context: context,
      okLabel: L10n.of(context).ok,
      cancelLabel: L10n.of(context).cancel,
      prefixText: 'https://',
      hintText: Matrix.of(context).client.homeserver?.host,
      initialText: searchServer,
      keyboardType: TextInputType.url,
      autocorrect: false,
      validator: (server) => server.contains('.') == true
          ? null
          : L10n.of(context).invalidServerName,
    );
    if (newServer == null) return;
    Matrix.of(context).store.setString(_serverStoreNamespace, newServer);
    setState(() {
      searchServer = newServer;
    });
    _coolDown?.cancel();
    _coolDown = Timer(const Duration(milliseconds: 500), _search);
  }

  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocusNode = FocusNode();

  void _search() async {
    final client = Matrix.of(context).client;
    if (!isSearching) {
      setState(() {
        isSearching = true;
      });
    }
    SearchUserDirectoryResponse? userSearchResult;
    QueryPublicRoomsResponse? roomSearchResult;
    final searchQuery = searchController.text.trim();
    try {
      roomSearchResult = await client.queryPublicRooms(
        server: searchServer,
        filter: PublicRoomQueryFilter(genericSearchTerm: searchQuery),
        limit: 20,
      );

      if (searchQuery.isValidMatrixIdStrict() &&
          searchQuery.sigil == '#' &&
          roomSearchResult.chunk.any(
                (room) => room.canonicalAlias == searchQuery,
              ) ==
              false) {
        final response = await client.getRoomIdByAlias(searchQuery);
        final roomId = response.roomId;
        if (roomId != null) {
          roomSearchResult.chunk.add(
            PublishedRoomsChunk(
              name: searchQuery,
              guestCanJoin: false,
              numJoinedMembers: 0,
              roomId: roomId,
              worldReadable: false,
              canonicalAlias: searchQuery,
            ),
          );
        }
      }
      userSearchResult = await client.searchUserDirectory(
        searchController.text,
        limit: 20,
      );
    } catch (e, s) {
      Logs().w('Searching has crashed', e, s);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toLocalizedString(context))));
    }
    if (!isSearchMode) return;
    setState(() {
      isSearching = false;
      this.roomSearchResult = roomSearchResult;
      this.userSearchResult = userSearchResult;
      searchResultClient = client;
    });
  }

  void onSearchEnter(String text, {bool globalSearch = true}) {
    if (text.isEmpty) {
      cancelSearch(unfocus: false);
      return;
    }

    setState(() {
      isSearchMode = true;
    });
    _coolDown?.cancel();
    if (globalSearch) {
      _coolDown = Timer(const Duration(milliseconds: 500), _search);
    }
  }

  void startSearch() {
    _startupFilterPending = false;
    setState(() {
      isSearchMode = true;
    });
    searchFocusNode.requestFocus();
    _coolDown?.cancel();
    _coolDown = Timer(const Duration(milliseconds: 500), _search);
  }

  void cancelSearch({bool unfocus = true}) {
    setState(() {
      searchController.clear();
      isSearchMode = false;
      roomSearchResult = userSearchResult = null;
      searchResultClient = null;
      isSearching = false;
    });
    if (unfocus) searchFocusNode.unfocus();
  }

  BoxConstraints? snappingSheetContainerSize;

  final ScrollController scrollController = ScrollController();
  final ValueNotifier<bool> scrolledToTop = ValueNotifier(true);

  // final StreamController<Client> _clientStream = StreamController.broadcast();

  // Stream<Client> get clientStream => _clientStream.stream;

  void addAccountAction() => context.go('/addaccount');

  void _onScroll() {
    final newScrolledToTop = scrollController.position.pixels <= 0;
    if (newScrolledToTop != scrolledToTop.value) {
      scrolledToTop.value = newScrolledToTop;
    }
  }

  void editSpace(BuildContext context, String spaceId) async {
    await Matrix.of(context).client.getRoomById(spaceId)!.postLoad();
    if (mounted) {
      context.push('/rooms/$spaceId/details');
    }
  }

  void _recomputeCachedSpaces() {
    _cachedSpaces = Matrix.of(
      context,
    ).client.rooms.where((r) => r.isSpace).toList();
    _cachedSpacesIds = _cachedSpaces!.map((space) => space.id).toList();
  }

  List<String>? _cachedSpacesIds;
  List<Room>? _cachedSpaces;
  Map<String, Room>? _cachedSpaceDelegateCandidates;

  void _recomputeSpaceDelegateCandidates() {
    final spaceDelegateCandidates = <String, Room>{};
    for (final space in spaces) {
      for (final spaceChild in space.spaceChildren) {
        final roomId = spaceChild.roomId;
        if (roomId == null) continue;
        spaceDelegateCandidates[roomId] = space;
      }
    }
    _cachedSpaceDelegateCandidates = spaceDelegateCandidates;
  }

  Map<String, Room> get spaceDelegateCandidates {
    if (_cachedSpaceDelegateCandidates == null) {
      _recomputeSpaceDelegateCandidates();
    }
    return _cachedSpaceDelegateCandidates ?? {};
  }

  List<Room> get spaces {
    if (_cachedSpaces == null) {
      _recomputeCachedSpaces();
    }
    return _cachedSpaces ?? [];
  }

  List<String> get spacesIds {
    if (_cachedSpacesIds == null) {
      _recomputeCachedSpaces();
    }
    return _cachedSpacesIds ?? [];
  }

  String? get activeChat => widget.activeChat;

  void _processIncomingSharedMedia(List<SharedMediaFile> files) async {
    files.removeWhere(
      (file) =>
          file.path.startsWith(AppConfig.deepLinkPrefix) ||
          file.path.startsWith(AppConfig.appSsoUrlScheme) ||
          Uri.tryParse(file.path)?.scheme == 'matrix',
    );

    if (files.isEmpty) return;

    final matrix = Matrix.of(context);
    final loggedInClients = matrix.widget.clients
        .where((client) => client.isLogged())
        .toList();

    if (loggedInClients.length > 1) {
      final selectedClient = await showAccountChooserDialog(
        context: context,
        clients: loggedInClients,
      );
      if (!mounted) return;
      if (selectedClient == null) return;
      if (selectedClient != matrix.client) {
        setActiveClient(selectedClient);
      }
    }

    showScaffoldDialog(
      context: context,
      builder: (context) => ShareScaffoldDialog(
        items: files.map((file) {
          if ({SharedMediaType.text, SharedMediaType.url}.contains(file.type)) {
            return TextShareItem(file.path);
          }
          return FileShareItem(
            XFile(
              file.path.replaceFirst('file://', ''),
              mimeType: file.mimeType,
            ),
          );
        }).toList(),
      ),
    );
  }

  void _processIncomingUris(Uri? uri) async {
    if (uri == null) return;
    _startupFilterPending = false;
    Logs().w("Processing incoming url: ${uri.toString()}");
    context.go('/rooms');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (uri.host == 'matrix.to') {
        UrlLauncher(context, uri.toString()).openMatrixToUrl();
      } else if (uri.scheme == 'matrix') {
        UrlLauncher(context, uri.toString()).openMatrixUrl();
      }
    });
  }

  void _initReceiveSharingIntent() {
    if (!PlatformInfos.isMobile) return;

    // For sharing images coming from outside the app while the app is in the memory
    _intentFileStreamSubscription = ReceiveSharingIntent.instance
        .getMediaStream()
        .listen(_processIncomingSharedMedia, onError: print);

    // For sharing images coming from outside the app while the app is closed
    ReceiveSharingIntent.instance.getInitialMedia().then(
      _processIncomingSharedMedia,
    );

    // For receiving shared Uris
    _intentUriStreamSubscription = AppLinks().uriLinkStream.listen(
      _processIncomingUris,
    );

    if (PlatformInfos.isAndroid) {
      final shortcuts = FlutterShortcuts();
      shortcuts.initialize().then(
        (_) => shortcuts.listenAction((action) {
          if (!mounted) return;
          UrlLauncher(context, action).launchUrl();
        }),
      );
    }
  }

  List<StreamSubscription<SyncUpdate>> _syncSubscriptions = [];

  void _onAnyClientRoomUpdate(SyncUpdate _) {
    _cachedFilteredRooms = null;
    _cachedSpaces = null;
    _cachedSpacesIds = null;
    _cachedSpaceDelegateCandidates = null;
    if (mounted &&
        ((activeFilter == .unread && newChatInAppBar) ||
            (AppSettings.hideEmptyUnreadTab.value &&
                _wasUnreadTabVisible != showUnreadTab))) {
      setState(_fallbackFromEmptyUnread);
    }
  }

  @override
  void didUpdateWidget(covariant ChatList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeChat != null) _startupFilterPending = false;
  }

  @override
  void initState() {
    _initReceiveSharingIntent();

    scrollController.addListener(_onScroll);
    final router = GoRouter.of(context);
    final matrix = Matrix.of(context);
    _startupFilterPending =
        !matrix.initialChatListOpened &&
        widget.activeChat == null &&
        _isRoomsLanding(router.routeInformationProvider.value.uri);
    matrix.initialChatListOpened = true;
    if (AppSettings.startInUnread.value && _startupFilterPending) {
      _applyStartupUnread();
    }
    _waitForFirstSync();
    _hackyWebRTCFixForWeb();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        searchServer = Matrix.of(
          context,
        ).store.getString(_serverStoreNamespace);
        Matrix.of(
          context,
        ).backgroundPush?.setupPush(Matrix.of(context).widget.clients);
        UpdateNotifier.showUpdateSnackBar(context);
        checkForUpdates(context);
      }

      // Workaround for system UI overlay style not applied on app start
      SystemChrome.setSystemUIOverlayStyle(
        Theme.of(context).appBarTheme.systemOverlayStyle!,
      );
    });

    _syncSubscriptions = Matrix.of(context).widget.clients
        .map(
          (c) => c.onSync.stream
              .where((s) => s.hasRoomUpdate)
              .listen(_onAnyClientRoomUpdate),
        )
        .toList();

    _activeClientChanges = Matrix.of(context).activeClientChanges
      ..addListener(_onActiveClientChanged);
    _listenForRoomTags();

    if (roomTags.containsKey(AppSettings.chatFilter.value)) {
      activeFilter = .tag;
      activeTag = AppSettings.chatFilter.value;
    }

    super.initState();
  }

  void _listenForRoomTags() {
    _onRoomTagUpdate?.cancel();
    _updateRoomTags();
    _onRoomTagUpdate = Matrix.of(context).client.onSync.stream
        .where(
          (update) =>
              update.rooms?.join?.values.any(
                (roomUpdate) =>
                    roomUpdate.accountData?.any(
                      (accountData) => accountData.type == 'm.tag',
                    ) ??
                    false,
              ) ??
              false,
        )
        .listen(_updateRoomTags);
  }

  void _onActiveClientChanged() {
    _startupFilterPending = false;
    setState(() {
      _cachedFilteredRooms = null;
      _cachedSpaces = null;
      _cachedSpacesIds = null;
      _cachedSpaceDelegateCandidates = null;
      _activeSpaceId = null;
      activeFilter = AppSettings.separateChatTypes.value
          ? .messages
          : .allChats;
      activeTag = null;
    });
    _listenForRoomTags();
  }

  @override
  void dispose() {
    _activeClientChanges.removeListener(_onActiveClientChanged);
    _intentDataStreamSubscription?.cancel();
    _intentFileStreamSubscription?.cancel();
    _intentUriStreamSubscription?.cancel();
    for (final sub in _syncSubscriptions) {
      sub.cancel();
    }
    _onRoomTagUpdate?.cancel();
    scrollController.removeListener(_onScroll);
    scrollController.dispose();
    searchController.dispose();
    searchFocusNode.dispose();
    scrolledToTop.dispose();
    super.dispose();
  }

  void chatContextAction(
    Room room,
    BuildContext posContext, [
    Room? space,
  ]) async {
    final overlay =
        Overlay.of(posContext).context.findRenderObject() as RenderBox;

    final button = posContext.findRenderObject() as RenderBox;

    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(const Offset(0, -65), ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero) + const Offset(-50, 0),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    final displayname = room.vexteraDisplayname(
      MatrixLocals(L10n.of(context)),
    );

    final spacesWithPowerLevels = room.client.rooms
        .where(
          (space) =>
              space.isSpace &&
              space.canChangeStateEvent(EventTypes.SpaceChild) &&
              !space.spaceChildren.any((c) => c.roomId == room.id),
        )
        .toList();

    final action = await showMenu<ChatContextAction>(
      context: posContext,
      position: position,
      items: [
        PopupMenuItem(
          value: ChatContextAction.open,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!AppSettings.hideAvatarsInInvites.value ||
                  room.membership != Membership.invite)
                Avatar(
                  mxContent: room.avatar,
                  client: room.client,
                  size: Avatar.defaultSize / 2,
                  name: displayname,
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  displayname,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  overflow: .ellipsis,
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        if (space != null)
          PopupMenuItem(
            value: ChatContextAction.goToSpace,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!AppSettings.hideAvatarsInInvites.value ||
                    room.membership != Membership.invite)
                  Avatar(
                    mxContent: space.avatar,
                    client: space.client,
                    size: Avatar.defaultSize / 2,
                    name: space.getLocalizedDisplayname(),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    L10n.of(context).goToSpace(space.getLocalizedDisplayname()),
                  ),
                ),
              ],
            ),
          ),
        if (room.membership == Membership.join) ...[
          PopupMenuItem(
            value: ChatContextAction.mute,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  room.pushRuleState == PushRuleState.notify
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_off,
                ),
                const SizedBox(width: 12),
                Text(
                  room.pushRuleState == PushRuleState.notify
                      ? L10n.of(context).muteChat
                      : L10n.of(context).unmuteChat,
                ),
              ],
            ),
          ),
          PopupMenuItem(
            value: ChatContextAction.markUnread,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  room.markedUnread
                      ? Icons.mark_as_unread
                      : Icons.mark_as_unread_outlined,
                ),
                const SizedBox(width: 12),
                Text(
                  room.markedUnread
                      ? L10n.of(context).markAsRead
                      : L10n.of(context).markAsUnread,
                ),
              ],
            ),
          ),
          if (!room.isLowPriority)
            PopupMenuItem(
              value: ChatContextAction.favorite,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    room.isFavourite ? Icons.push_pin : Icons.push_pin_outlined,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    room.isFavourite
                        ? L10n.of(context).unpin
                        : L10n.of(context).pin,
                  ),
                ],
              ),
            ),
          if (!room.isFavourite)
            PopupMenuItem(
              value: ChatContextAction.lowPriority,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    room.isLowPriority
                        ? Icons.low_priority
                        : Icons.low_priority_outlined,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    room.isFavourite
                        ? L10n.of(context).unsetLowPriority
                        : L10n.of(context).setLowPriority,
                  ),
                ],
              ),
            ),
          if (activeTag == null)
            PopupMenuItem(
              value: ChatContextAction.addTag,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.bookmark_add_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).addTag),
                ],
              ),
            )
          else
            PopupMenuItem(
              value: ChatContextAction.removeTag,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.bookmark_remove_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).removeTag),
                ],
              ),
            ),
          if (spacesWithPowerLevels.isNotEmpty)
            PopupMenuItem(
              value: ChatContextAction.addToSpace,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.group_work_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).addToSpace),
                ],
              ),
            ),
        ],
        if (room.membership == Membership.invite)
          PopupMenuItem(
            value: ChatContextAction.join,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Text(
                  L10n.of(context).accept,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        if (room.isDirectChat || room.membership == Membership.invite)
          PopupMenuItem(
            value: ChatContextAction.block,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.block_outlined,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 12),
                Text(
                  L10n.of(context).block,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ),
          ),
        PopupMenuItem(
          value: ChatContextAction.leave,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.logout_outlined,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
              const SizedBox(width: 12),
              Text(
                room.membership == Membership.invite
                    ? L10n.of(context).delete
                    : L10n.of(context).leave,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    if (action == null) return;
    if (!mounted) return;

    switch (action) {
      case ChatContextAction.join:
        final joinResult = await showFutureLoadingSnackbar(
          context: context,
          future: () async {
            final waitForRoom = room.client.waitForRoomInSync(
              room.id,
              join: true,
            );
            await room.join();
            await waitForRoom;
          },
          exceptionContext: ExceptionContext.joinRoom,
        );
        if (joinResult.error != null) return;
        return;
      case ChatContextAction.open:
        onChatTap(room);
        return;
      case ChatContextAction.goToSpace:
        setActiveSpace(space!.id);
        return;
      case ChatContextAction.favorite:
        await showFutureLoadingSnackbar(
          context: context,
          future: () => room.setFavourite(!room.isFavourite),
        );
        return;
      case ChatContextAction.lowPriority:
        await showFutureLoadingSnackbar(
          context: context,
          future: () => room.setLowPriority(!room.isLowPriority),
        );
        return;
      case ChatContextAction.addTag:
        final existingTags = List.of(roomTags.keys);
        existingTags.removeWhere((tag) => room.tags.containsKey(tag));
        String? tag;
        if (existingTags.isNotEmpty) {
          tag = await showModalActionPopup<String?>(
            context: context,
            actions: [
              ...existingTags.map((tag) {
                final displayTag = tag.replaceFirst('u.', '');
                return AdaptiveModalAction(
                  label: displayTag,
                  value: displayTag,
                );
              }),
              AdaptiveModalAction(
                label: L10n.of(context).createNewTag,
                value: null,
              ),
            ],
          );
          if (!mounted) return;
        }
        tag ??= await showTextInputDialog(
          context: context,
          title: L10n.of(context).addTag,
          hintText: L10n.of(context).tagName,
        );
        final newTag = tag;
        if (!mounted) return;
        if (newTag == null) return;
        await showFutureLoadingSnackbar(
          context: context,
          future: () => room.addTag('u.$newTag'),
        );
        return;
      case ChatContextAction.removeTag:
        await showFutureLoadingSnackbar(
          context: context,
          future: () => room.removeTag(activeTag!),
        );
        return;
      case ChatContextAction.markUnread:
        await showFutureLoadingSnackbar(
          context: context,
          future: () => room.markUnread(!room.markedUnread),
        );
        return;
      case ChatContextAction.mute:
        await showFutureLoadingSnackbar(
          context: context,
          future: () => room.setPushRuleState(
            room.pushRuleState == PushRuleState.notify
                ? PushRuleState.mentionsOnly
                : PushRuleState.notify,
          ),
        );
        return;
      case ChatContextAction.leave:
        final confirmed = await showOkCancelAlertDialog(
          context: context,
          title: L10n.of(context).areYouSure,
          message: L10n.of(context).archiveRoomDescription,
          okLabel: L10n.of(context).leave,
          cancelLabel: L10n.of(context).cancel,
          isDestructive: true,
        );
        if (confirmed == OkCancelResult.cancel) return;
        if (!mounted) return;

        await showFutureLoadingSnackbar(context: context, future: room.leave);

        return;
      case ChatContextAction.addToSpace:
        final space = await showModalActionPopup(
          context: context,
          title: L10n.of(context).space,
          actions: spacesWithPowerLevels
              .map(
                (space) => AdaptiveModalAction(
                  value: space,
                  label: space.getLocalizedDisplayname(
                    MatrixLocals(L10n.of(context)),
                  ),
                ),
              )
              .toList(),
        );
        if (space == null) return;
        await showFutureLoadingSnackbar(
          context: context,
          future: () => space.setSpaceChild(room.id),
        );
      case ChatContextAction.block:
        final userId = room
            .getState(EventTypes.RoomMember, room.client.userID!)
            ?.senderId;
        context.go('/rooms/settings/security/ignorelist', extra: userId);
    }
  }

  void dismissStatusList() async {
    final result = await showOkCancelAlertDialog(
      title: L10n.of(context).hidePresences,
      context: context,
    );
    if (result == OkCancelResult.ok) {
      AppSettings.showPresences.setItem(false);
      if (!mounted) return;
      setState(() {});
    }
  }

  void setStatus() => setOwnStatus(context);

  bool _isRoomsLanding(Uri uri) => uri.path == '/rooms' && !uri.hasQuery;

  Future<void> _applyStartupUnread() async {
    final router = GoRouter.of(context);
    final clients = visibleClients;
    final activeClient = Matrix.of(context).client;
    await Future.wait([
      for (final client in clients) ?client.roomsLoading,
    ]);
    if (!mounted || !_startupFilterPending) return;
    if (unreadRooms.isEmpty && activeClient.prevBatch == null) {
      await activeClient.onSyncStatus.stream.firstWhere(
        (status) => status.status == SyncStatus.finished,
      );
    }
    if (!mounted || !_startupFilterPending) return;
    _startupFilterPending = false;
    if (!AppSettings.startInUnread.value ||
        !_isRoomsLanding(router.routeInformationProvider.value.uri) ||
        activeTag != null ||
        unreadRooms.isEmpty) {
      return;
    }
    setState(() {
      activeFilter = .unread;
      _cachedFilteredRooms = null;
    });
  }

  bool waitForFirstSync = false;

  Future<void> _waitForFirstSync() async {
    final router = GoRouter.of(context);
    final client = Matrix.of(context).client;
    await client.roomsLoading;
    await client.accountDataLoading;
    await client.userDeviceKeysLoading;
    if (client.prevBatch == null) {
      await client.onSyncStatus.stream.firstWhere(
        (status) => status.status == SyncStatus.finished,
      );

      if (!mounted) return;
      setState(() {
        waitForFirstSync = true;
      });
    }
    if (!mounted) return;
    setState(() {
      waitForFirstSync = true;
    });

    if (client.userDeviceKeys[client.userID!]?.deviceKeys.values.any(
          (device) => !device.verified && !device.blocked,
        ) ??
        false) {
      late final ScaffoldFeatureController controller;
      final theme = Theme.of(context);
      controller = ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 15),
          showCloseIcon: true,
          backgroundColor: theme.colorScheme.errorContainer,
          closeIconColor: theme.colorScheme.onErrorContainer,
          content: Text(
            L10n.of(context).oneOfYourDevicesIsNotVerified,
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          action: SnackBarAction(
            onPressed: () {
              controller.close();
              router.go('/rooms/settings/devices');
            },
            textColor: theme.colorScheme.onErrorContainer,
            label: L10n.of(context).settings,
          ),
        ),
      );
    }
  }

  /// Whether search and settings live in the bottom navigation bar instead of
  /// the app bar. Also hides the spaces navigation rail in column mode.
  bool get bottomNavigationActions =>
      AppSettings.bottomNavigationActions.value;

  bool get showNavigationRail =>
      AppSettings.displayNavigationRail.value ||
      (FluffyThemes.isColumnMode(context) && !bottomNavigationActions);

  /// With bottom navigation actions the modern app bar has room for a
  /// "new chat" button, which replaces the floating action button.
  bool get newChatInAppBar => bottomNavigationActions;

  /// The legacy app bar has no room for the bottom navigation actions layout.
  bool get useLegacyAppBar =>
      AppSettings.useLegacyChatListAppBar.value && !bottomNavigationActions;

  Future<void> markAllAsRead() async {
    final rooms = unreadRooms.toList();
    await showFutureLoadingDialog(
      context: context,
      future: () => Future.wait(rooms.map(_markRoomAsRead)),
    );
  }

  Future<void> _markRoomAsRead(Room room) async {
    if (room.markedUnread) await room.markUnread(false);
    final eventId = room.lastEvent?.eventId;
    if (eventId == null) return;
    await room.setReadMarker(
      eventId,
      mRead: eventId,
      public: shouldSendPublicReadReceipts(room.client, room.id),
    );
  }

  void startSearchFromNavigation() {
    if (scrollController.hasClients) scrollController.jumpTo(0);
    startSearch();
  }

  void setActiveFilter(ActiveFilter filter, [String? tag]) {
    _startupFilterPending = false;
    if (filter == .tag && tag == null) {
      throw 'Must set a tag when setting filter to tags!';
    }
    setState(() {
      _cachedFilteredRooms = null;
      activeTag = tag;
      activeFilter = filter;
      if (filter != .spaces && activeSpaceId != null) {
        _activeSpaceId = null;
      }
    });
    AppSettings.chatFilter.setItem(filter == .tag ? tag! : filter.name);
  }

  static void switchAccount(
    BuildContext context,
    Client client, {
    bool goToRooms = true,
  }) {
    Matrix.of(context).setActiveClient(client);
    if (goToRooms) context.go('/rooms');
  }

  void setActiveClient(Client client) {
    final alreadyActive = client == Matrix.of(context).client;
    switchAccount(context, client);
    if (alreadyActive) _onActiveClientChanged();
  }

  void setActiveBundle(String bundle) {
    _startupFilterPending = false;
    context.go('/rooms');
    setState(() {
      _cachedFilteredRooms = null;
      _activeSpaceId = null;
      Matrix.of(context).activeBundle = bundle;
      if (!Matrix.of(
        context,
      ).currentBundle!.any((client) => client == Matrix.of(context).client)) {
        Matrix.of(
          context,
        ).setActiveClient(Matrix.of(context).currentBundle!.first);
      }
    });
  }

  void editBundlesForAccount(String? userId, String? activeBundle) async {
    final l10n = L10n.of(context);
    final client = Matrix.of(
      context,
    ).widget.clients[Matrix.of(context).getClientIndexByMatrixId(userId!)];
    final action = await showModalActionPopup<EditBundleAction>(
      context: context,
      title: L10n.of(context).editBundlesForAccount,
      cancelLabel: L10n.of(context).cancel,
      actions: [
        AdaptiveModalAction(
          value: EditBundleAction.addToBundle,
          label: L10n.of(context).addToBundle,
        ),
        if (activeBundle != client.userID)
          AdaptiveModalAction(
            value: EditBundleAction.removeFromBundle,
            label: L10n.of(context).removeFromBundle,
          ),
      ],
    );
    if (action == null) return;
    switch (action) {
      case EditBundleAction.addToBundle:
        final bundle = await showTextInputDialog(
          context: context,
          title: l10n.bundleName,
          hintText: l10n.bundleName,
        );
        if (bundle == null || bundle.isEmpty || bundle.isEmpty) return;
        await showFutureLoadingSnackbar(
          context: context,
          future: () => client.setAccountBundle(bundle),
        );
        break;
      case EditBundleAction.removeFromBundle:
        await showFutureLoadingSnackbar(
          context: context,
          future: () => client.removeFromAccountBundle(activeBundle!),
        );
    }
  }

  bool get displayBundles =>
      Matrix.of(context).hasComplexBundles &&
      Matrix.of(context).accountBundles.keys.length > 1;

  String? get secureActiveBundle {
    if (Matrix.of(context).activeBundle == null ||
        !Matrix.of(
          context,
        ).accountBundles.keys.contains(Matrix.of(context).activeBundle)) {
      return Matrix.of(context).accountBundles.keys.first;
    }
    return Matrix.of(context).activeBundle;
  }

  void resetActiveBundle() {
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      setState(() {
        Matrix.of(context).activeBundle = null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    _fallbackFromEmptyUnread();
    _wasUnreadTabVisible = showUnreadTab;
    return ChatListView(this);
  }

  void _hackyWebRTCFixForWeb() {
    ChatList.contextForVoip = context;
  }

  Future<void> dehydrate() => Matrix.of(context).dehydrateAction(context);
}

enum EditBundleAction { addToBundle, removeFromBundle }

enum InviteActions { accept, decline, block }

enum ChatContextAction {
  join,
  open,
  goToSpace,
  favorite,
  lowPriority,
  addTag,
  removeTag,
  markUnread,
  mute,
  leave,
  addToSpace,
  block,
}
