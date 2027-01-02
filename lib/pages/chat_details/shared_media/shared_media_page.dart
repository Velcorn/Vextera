import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_history.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_index.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_thumbnail.dart';
import 'package:extera_next/pages/chat_search/chat_search_files_tab.dart';
import 'package:extera_next/pages/image_viewer/image_viewer.dart';
import 'package:extera_next/utils/adaptive_bottom_sheet.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/utils/url_launcher.dart';
import 'package:extera_next/widgets/background_audio_player.dart';
import 'package:extera_next/widgets/layouts/max_width_body.dart';
import 'package:extera_next/widgets/matrix.dart';

class SharedMediaPage extends StatelessWidget {
  final String roomId;

  const SharedMediaPage({required this.roomId, super.key});

  @override
  Widget build(BuildContext context) {
    final room = Matrix.of(context).client.getRoomById(RoomId(roomId));
    final l10n = L10n.of(context);
    return room == null
        ? Scaffold(
            appBar: AppBar(title: Text(l10n.sharedMediaTitle)),
            body: Center(
              child: Text(l10n.youAreNoLongerParticipatingInThisChat),
            ),
          )
        : _SharedMediaOverview(key: ObjectKey(room), room: room);
  }
}

class _SharedMediaOverview extends StatefulWidget {
  final Room room;

  const _SharedMediaOverview({required this.room, super.key});

  @override
  State<_SharedMediaOverview> createState() => _SharedMediaOverviewState();
}

class _SharedMediaOverviewState extends State<_SharedMediaOverview>
    with SingleTickerProviderStateMixin {
  static const _maxEmptyPages = 5;

  late final _index = SharedMediaIndex(widget.room);
  late final _tabs = TabController(length: 4, vsync: this);
  // A switched-to TabBarView page mounts only during the transition, after
  // the tab-change frame has already run, so an attach schedules the fill.
  late final _scroll = List.generate(
    4,
    (_) => ScrollController(onAttach: (_) => _scheduleFill()),
  );
  SharedMediaResults? _results;
  int _activeTab = 0;
  int _emptyPages = 0;
  bool _loading = false;
  bool _caughtUp = false;
  bool _loadFailed = false;
  bool _fillScheduled = false;

  bool get _canAutoLoad =>
      _caughtUp && !_loading && !_loadFailed && !_index.reachedStart;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
    _loadMore();
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final controller in _scroll) {
      controller.dispose();
    }
    super.dispose();
  }

  int _activeCount() =>
      (switch (_activeTab) {
        0 => _results?.media.length,
        1 => _results?.files.length,
        2 => _results?.links.length,
        _ => _results?.voice.length,
      }) ??
      0;

  void _onTabChanged() {
    if (_activeTab == _tabs.index) return;
    _activeTab = _tabs.index;
    _emptyPages = 0;
    _scheduleFill();
  }

  /// Keeps at most one pending fill, so repeated attaches, tab changes and
  /// finished loads can not accumulate post-frame callbacks.
  void _scheduleFill() {
    if (_fillScheduled) return;
    _fillScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fillScheduled = false;
      _fillViewport();
    });
  }

  void _fillViewport() {
    if (!mounted || !_canAutoLoad || _emptyPages >= _maxEmptyPages) return;
    final controller = _scroll[_activeTab];
    if (controller.hasClients && controller.position.extentAfter == 0) {
      _loadMore();
    }
  }

  bool _onScroll(int tab, ScrollNotification notification) {
    if (tab != _activeTab || notification.depth != 0) return false;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _emptyPages = 0;
    } else if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _emptyPages = 0;
    }
    if (_canAutoLoad &&
        _emptyPages < _maxEmptyPages &&
        notification.metrics.extentAfter < 600) {
      WidgetsBinding.instance.addPostFrameCallback(_loadNearEnd);
    }
    return false;
  }

  void _loadNearEnd(Duration _) {
    if (!mounted || !_canAutoLoad || _emptyPages >= _maxEmptyPages) return;
    final controller = _scroll[_activeTab];
    if (controller.hasClients && controller.position.extentAfter < 600) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loading) return;
    final loadingOlder = _caughtUp;
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      if (loadingOlder) {
        await _index.loadOlder();
      } else {
        await _index.load();
        if (!mounted) return;
        setState(() => _results = SharedMediaResults(_index.events));
        await _index.catchUp();
        _caughtUp = true;
      }
    } catch (error, stack) {
      Logs().w('Unable to load shared media history', error, stack);
      _loadFailed = true;
    } finally {
      if (mounted) {
        setState(() {
          final before = _activeCount();
          if (_results != null) _results = SharedMediaResults(_index.events);
          if (loadingOlder && !_loadFailed) {
            _emptyPages = _activeCount() > before ? 0 : _emptyPages + 1;
          }
          _loading = false;
        });
        _scheduleFill();
      }
    }
  }

  Widget _footer(BuildContext context) {
    final l10n = L10n.of(context);
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
        ),
      );
    }
    if (!_loadFailed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: TextButton.icon(
          onPressed: _loadMore,
          icon: const Icon(Icons.refresh),
          label: Text(l10n.retry),
        ),
      ),
    );
  }

  void _openMedia(Event event) {
    if (event.content.containsKey('town.robin.msc3725.content_warning')) {
      _jumpToMessage(context, event);
    } else if (event.messageType == MessageTypes.Video &&
        !PlatformInfos.supportsVideoPlayer) {
      event.saveFile(context);
    } else {
      showDialog(
        context: context,
        useRootNavigator: false,
        builder: (_) => ImageViewer(
          event,
          outerContext: context,
          mediaEvents: _results?.media,
        ),
      );
    }
  }

  List<Widget> _mediaSlivers(BuildContext context, List<Event> events) {
    final months = <DateTime, List<Event>>{};
    for (final event in events) {
      final date = event.originServerTs.toLocal();
      (months[DateTime(date.year, date.month)] ??= []).add(event);
    }
    final monthFormat = DateFormat.yMMMM(
      Localizations.localeOf(context).toString(),
    );
    return [
      for (final MapEntry(key: month, value: items) in months.entries) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Text(
              monthFormat.format(month),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final event = items[index];
              return SharedMediaThumbnail(
                key: ValueKey(event.eventId),
                event: event,
                onTap: () => _openMedia(event),
                onLongPress: () => _showItemActions(context, event),
              );
            },
          ),
        ),
      ],
    ];
  }

  Widget _tab({
    required int index,
    required String storageKey,
    required IconData icon,
    required int count,
    required List<Widget> slivers,
  }) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) => _onScroll(index, notification),
      child: CustomScrollView(
        key: PageStorageKey(storageKey),
        controller: _scroll[index],
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (count == 0 && _results != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 48, 16, 12),
                child: Column(
                  children: [
                    Icon(icon, size: 48),
                    const SizedBox(height: 8),
                    Text(L10n.of(context).nothingFound),
                  ],
                ),
              ),
            ),
          ...slivers,
          SliverToBoxAdapter(child: _footer(context)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final media = _results?.media ?? const <Event>[];
    final files = _results?.files ?? const <Event>[];
    final links = _results?.links ?? const <SharedLink>[];
    final voice = _results?.voice ?? const <Event>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.sharedMediaTitle),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: l10n.sharedMediaTab),
            Tab(text: l10n.files),
            Tab(text: l10n.sharedLinksTab),
            Tab(text: l10n.sharedVoiceTab),
          ],
        ),
      ),
      body: MaxWidthBody(
        withScrolling: false,
        withoutVerticalPadding: true,
        child: TabBarView(
          controller: _tabs,
          children: [
            _tab(
              index: 0,
              storageKey: 'media',
              icon: Icons.photo_outlined,
              count: media.length,
              slivers: _mediaSlivers(context, media),
            ),
            _tab(
              index: 1,
              storageKey: 'files',
              icon: Icons.file_present_outlined,
              count: files.length,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(8),
                  sliver: SliverList.separated(
                    itemCount: files.length,
                    itemBuilder: (context, index) => ChatSearchFileTile(
                      event: files[index],
                      onLongPress: () =>
                          _showItemActions(context, files[index]),
                    ),
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                  ),
                ),
              ],
            ),
            _tab(
              index: 2,
              storageKey: 'links',
              icon: Icons.link,
              count: links.length,
              slivers: [
                SliverList.separated(
                  itemCount: links.length,
                  itemBuilder: (context, index) =>
                      _SharedLinkTile(link: links[index]),
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 72),
                ),
              ],
            ),
            _tab(
              index: 3,
              storageKey: 'voice',
              icon: Icons.mic_none_outlined,
              count: voice.length,
              slivers: [
                SliverList.separated(
                  itemCount: voice.length,
                  itemBuilder: (context, index) =>
                      _SharedVoiceTile(event: voice[index]),
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 72),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum _ItemAction { jump, save, share, copyLink, open }

Future<void> _showItemActions(
  BuildContext context,
  Event event, {
  Uri? link,
}) async {
  final l10n = L10n.of(context);
  final action = await showAdaptiveBottomSheet<_ItemAction>(
    context: context,
    isScrollControlled: false,
    builder: (context) => Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ItemActionTile(
              _ItemAction.jump,
              Icons.chat_outlined,
              l10n.goToMessage,
            ),
            if (link == null) ...[
              _ItemActionTile(
                _ItemAction.save,
                Icons.download_outlined,
                l10n.save,
              ),
              _ItemActionTile(
                _ItemAction.share,
                Icons.adaptive.share_outlined,
                l10n.share,
              ),
            ] else ...[
              _ItemActionTile(
                _ItemAction.copyLink,
                Icons.copy_outlined,
                l10n.copyLink,
              ),
              _ItemActionTile(_ItemAction.open, Icons.open_in_new, l10n.open),
            ],
          ],
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case _ItemAction.jump:
      _jumpToMessage(context, event);
    case _ItemAction.save:
      event.saveFile(context);
    case _ItemAction.share:
      event.shareFile(context);
    case _ItemAction.copyLink:
      await Clipboard.setData(ClipboardData(text: link.toString()));
    case _ItemAction.open:
      UrlLauncher(context, link.toString()).launchUrl();
    case null:
      break;
  }
}

class _ItemActionTile extends StatelessWidget {
  final _ItemAction action;
  final IconData icon;
  final String label;

  const _ItemActionTile(this.action, this.icon, this.label);

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    onTap: () => Navigator.pop(context, action),
  );
}

void _jumpToMessage(BuildContext context, Event event) {
  context.go(
    Uri(
      pathSegments: ['', 'rooms', event.room.id],
      queryParameters: {'event': event.eventId},
    ).toString(),
  );
}

String _shortDate(BuildContext context, Event event) => DateFormat.MMMd(
  Localizations.localeOf(context).toString(),
).format(event.originServerTs.toLocal());

class _SharedLinkTile extends StatelessWidget {
  final SharedLink link;

  const _SharedLinkTile({required this.link});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.secondaryContainer,
        foregroundColor: theme.colorScheme.onSecondaryContainer,
        child: const Icon(Icons.link),
      ),
      title: Text(link.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        link.url.host,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(
        _shortDate(context, link.event),
        style: theme.textTheme.bodySmall,
      ),
      onTap: () => UrlLauncher(context, link.url.toString()).launchUrl(),
      onLongPress: () => _showItemActions(context, link.event, link: link.url),
    );
  }
}

class _SharedVoiceTile extends StatelessWidget {
  final Event event;

  const _SharedVoiceTile({required this.event});

  Future<void> _toggle(
    BuildContext context,
    BackgroundAudioPlayerState player,
  ) async {
    try {
      if (player.isTrackPlaying(event.eventId)) {
        await player.pause();
      } else {
        await player.playFromEvent(event);
      }
    } catch (error, stack) {
      Logs().w('Unable to play shared voice message', error, stack);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L10n.of(context).oopsSomethingWentWrong)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final player = BackgroundAudioPlayer.of(context);
    final sender = event.senderFromMemoryOrFallback.calcDisplayname(
      i18n: MatrixLocals(l10n),
    );
    final duration = sharedMediaDuration(event);
    return ListenableBuilder(
      listenable: Listenable.merge([
        player.statusNotifier,
        player.trackNotifier,
      ]),
      builder: (context, _) {
        final playing = player.isTrackPlaying(event.eventId);
        final loading =
            player.isTrackLoaded(event.eventId) &&
            player.status == BackgroundAudioStatus.loading;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: theme.colorScheme.secondaryContainer,
            foregroundColor: theme.colorScheme.onSecondaryContainer,
            child: Icon(playing ? Icons.pause : Icons.play_arrow),
          ),
          title: Text(sender, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(_shortDate(context, event)),
          trailing: duration == null ? null : Text(duration),
          onTap: loading ? null : () => _toggle(context, player),
          onLongPress: () => _showItemActions(context, event),
        );
      },
    );
  }
}
