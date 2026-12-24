import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_list/chat_list.dart';
import 'package:extera_next/pages/chat_list/client_chooser_button.dart';
import 'package:extera_next/utils/sync_status_localization.dart';
import 'package:extera_next/widgets/app_bar_logo.dart';
import '../../widgets/matrix.dart';

class ChatListHeader extends StatelessWidget {
  final ChatListController controller;
  final bool globalSearch;

  const ChatListHeader({
    super.key,
    required this.controller,
    this.globalSearch = true,
  });

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      floating: true,
      delegate: _ChatListHeaderDelegate(
        controller: controller,
        globalSearch: globalSearch,
        topPadding: MediaQuery.of(context).padding.top,
      ),
    );
  }
}

class _ChatListHeaderDelegate extends SliverPersistentHeaderDelegate {
  final ChatListController controller;
  final bool globalSearch;
  final double topPadding;

  bool isShrink = false;

  static const double _titleHeight = 56.0;
  static const double _searchBarHeight = 48.0; // 40 + 8 padding

  _ChatListHeaderDelegate({
    required this.controller,
    required this.globalSearch,
    required this.topPadding,
  });

  /// In bottom navigation mode the search bar is only shown while searching.
  bool get _searchBarHidden =>
      controller.bottomNavigationActions && !controller.isSearchMode;

  @override
  double get minExtent =>
      _titleHeight +
      topPadding +
      (controller.bottomNavigationActions && controller.isSearchMode
          ? _searchBarHeight
          : 0);

  @override
  double get maxExtent =>
      _titleHeight + topPadding + (_searchBarHidden ? 0 : _searchBarHeight);

  @override
  bool shouldRebuild(covariant _ChatListHeaderDelegate oldDelegate) => true;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final theme = Theme.of(context);
    final client = Matrix.of(context).client;
    final titleMode = AppSettings.appTitleText.value;

    // 0.0 = fully collapsed, 1.0 = fully expanded
    final progress = controller.isSearchMode
        ? 1.0
        : _searchBarHidden
        ? 0.0
        : (1.0 - (shrinkOffset / _searchBarHeight)).clamp(0.0, 1.0);

    return Material(
      surfaceTintColor: theme.colorScheme.surfaceTint,
      color: theme.colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.only(top: topPadding),
        child: Column(
          children: [
            SizedBox(
              height: _titleHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    if (titleMode == 'app' ||
                        (titleMode == 'user' && controller.showAllAccounts))
                      const AppBarLogo()
                    else if (titleMode == 'user')
                      FutureBuilder<Profile>(
                        future: client.fetchOwnProfile(),
                        builder: (context, snapshot) {
                          return Text(
                            snapshot.hasData && snapshot.data != null
                                ? snapshot.data!.displayName ??
                                      snapshot.data!.userId
                                : AppConfig.applicationName,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          );
                        },
                      ),
                    const Spacer(),
                    if (controller.bottomNavigationActions) ...[
                      _SyncStatusIndicator(client: client),
                      IconButton(
                        tooltip: L10n.of(context).newChat,
                        onPressed: () => context.go('/rooms/newprivatechat'),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ] else if (progress == 0.0 && !controller.isSearchMode)
                      IconButton(
                        onPressed: () {
                          controller.scrollController.animateTo(
                            0,
                            duration: FluffyThemes.animationDuration,
                            curve: FluffyThemes.animationCurve,
                          );
                          controller.isSearchMode = true;
                          controller.searchFocusNode.requestFocus();
                        },
                        icon: const Icon(Icons.search),
                      ),
                    if (!controller.bottomNavigationActions)
                      ClientChooserButton(controller),
                  ],
                ),
              ),
            ),

            ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: progress,
                child: Opacity(
                  opacity: progress,
                  child: Padding(
                    padding: const EdgeInsets.only(
                      left: 16,
                      right: 16,
                      bottom: 8,
                    ),
                    child: StreamBuilder(
                      stream: client.onSyncStatus.stream,
                      builder: (context, snapshot) {
                        final status =
                            client.onSyncStatus.value ??
                            const SyncStatusUpdate(
                              SyncStatus.waitingForResponse,
                            );
                        final hide =
                            client.onSync.value != null &&
                            status.status != SyncStatus.error &&
                            client.prevBatch != null;
                        return SizedBox(
                          height: 40,
                          child: TextField(
                            controller: controller.searchController,
                            focusNode: controller.searchFocusNode,
                            textInputAction: TextInputAction.search,
                            style: const TextStyle(fontSize: 14),
                            onChanged: (text) => controller.onSearchEnter(
                              text,
                              globalSearch: false,
                            ),
                            onSubmitted: (text) => controller.onSearchEnter(
                              text,
                              globalSearch: globalSearch,
                            ),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: theme.colorScheme.secondaryContainer,
                              border: OutlineInputBorder(
                                borderSide: BorderSide.none,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              hintText: hide
                                  ? L10n.of(context).searchChatsRooms
                                  : status.calcLocalizedString(context),
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: status.error != null
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.onSecondaryContainer,
                                fontWeight: FontWeight.normal,
                              ),
                              prefixIcon: hide
                                  ? controller.isSearchMode
                                        ? IconButton(
                                            tooltip: L10n.of(context).cancel,
                                            icon: const Icon(
                                              Icons.close_outlined,
                                              size: 20,
                                            ),
                                            onPressed: controller.cancelSearch,
                                            color: theme
                                                .colorScheme
                                                .onSecondaryContainer,
                                          )
                                        : IconButton(
                                            onPressed: controller.startSearch,
                                            icon: Icon(
                                              Icons.search_outlined,
                                              size: 20,
                                              color: theme
                                                  .colorScheme
                                                  .onSecondaryContainer,
                                            ),
                                          )
                                  : Container(
                                      margin: const EdgeInsets.all(2),
                                      child: SizedBox.square(
                                        dimension: 24,
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            constraints: const .tightFor(
                                              width: 24,
                                              height: 24,
                                            ),
                                            strokeWidth: 2,
                                            value: status.progress,
                                            valueColor: status.error != null
                                                ? AlwaysStoppedAnimation<Color>(
                                                    theme.colorScheme.error,
                                                  )
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ),
                              suffixIcon:
                                  controller.isSearchMode && globalSearch
                                  ? controller.isSearching
                                        ? const Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 8.0,
                                              horizontal: 10,
                                            ),
                                            child: SizedBox.square(
                                              dimension: 20,
                                              child:
                                                  CircularProgressIndicator.adaptive(
                                                    strokeWidth: 2,
                                                  ),
                                            ),
                                          )
                                        : TextButton.icon(
                                            onPressed: controller.setServer,
                                            style: TextButton.styleFrom(
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              textStyle: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              size: 14,
                                            ),
                                            label: Text(
                                              controller.searchServer ??
                                                  Matrix.of(
                                                    context,
                                                  ).client.homeserver!.host,
                                              maxLines: 2,
                                            ),
                                          )
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Replaces the sync progress shown in the search bar hint when the search bar
/// is hidden.
class _SyncStatusIndicator extends StatelessWidget {
  final Client client;

  const _SyncStatusIndicator({required this.client});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder(
      stream: client.onSyncStatus.stream,
      builder: (context, snapshot) {
        final status =
            client.onSyncStatus.value ??
            const SyncStatusUpdate(SyncStatus.waitingForResponse);
        final synced =
            client.onSync.value != null &&
            status.status != SyncStatus.error &&
            client.prevBatch != null;
        if (synced) return const SizedBox.shrink();
        return Tooltip(
          message: status.calcLocalizedString(context),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: status.progress,
                valueColor: status.error != null
                    ? AlwaysStoppedAnimation<Color>(theme.colorScheme.error)
                    : null,
              ),
            ),
          ),
        );
      },
    );
  }
}
