import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/pages/chat_list/chat_list.dart';
import 'package:extera_next/pages/chat_list/chat_list_bottom_navbar.dart';
import 'package:extera_next/pages/chat_list/chat_list_legacy_bottom_navbar.dart';
import 'package:extera_next/pages/dialer/livekit_call_manager.dart';
import 'package:extera_next/pages/dialer/mini_livekit_call_controls.dart';
import 'package:extera_next/widgets/drawer.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/navigation_rail.dart';
import 'package:extera_next/widgets/scroll_refresh_rate.dart';
import 'chat_list_body.dart';
import 'chat_list_fab.dart';

class ChatListView extends StatelessWidget {
  final ChatListController controller;

  const ChatListView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final matrix = Matrix.of(context);
    final client = matrix.client;
    final theme = Theme.of(context);

    final fab = AppSettings.useLegacyNavBar.value
        ? ValueListenableBuilder(
            valueListenable: controller.scrolledToTop,
            builder: (context, scrolledToTop, _) =>
                ChatListFab(controller, extended: scrolledToTop),
          )
        : ChatListFab(controller);

    final modern =
        !controller.isSearchMode &&
        !AppSettings.useLegacyNavBar.value &&
        client.rooms.isNotEmpty;

    return PopScope(
      canPop: !controller.isSearchMode && controller.activeSpaceId == null,
      onPopInvokedWithResult: (pop, _) {
        if (pop) return;
        if (controller.activeSpaceId != null) {
          controller.clearActiveSpace();
          return;
        }
        if (controller.isSearchMode) {
          controller.cancelSearch();
          return;
        }
      },
      child: Row(
        children: [
          if (controller.showNavigationRail) ...[
            SpacesNavigationRail(
              activeSpaceId: controller.activeSpaceId,
              onGoToChats: controller.clearActiveSpace,
              onGoToSpaceId: controller.setActiveSpace,
              rootSpaces: matrix.rootSpaces,
            ),
            Container(color: Theme.of(context).dividerColor, width: 1),
          ],
          Expanded(
            child: GestureDetector(
              onTap: FocusManager.instance.primaryFocus?.unfocus,
              excludeFromSemantics: true,
              behavior: HitTestBehavior.translucent,
              child: Scaffold(
                drawer:
                    controller.showNavigationRail ||
                        controller.bottomNavigationActions
                    ? null
                    : ExteraDrawer(
                        activeSpaceId: controller.activeSpaceId,
                        onGoToChats: controller.clearActiveSpace,
                        onGoToSpaceId: controller.setActiveSpace,
                        rootSpaces: matrix.rootSpaces,
                      ),
                body: Stack(
                  children: [
                    ScrollRefreshRate(child: ChatListViewBody(controller)),
                    if (client.rooms.isNotEmpty &&
                        !controller.isSearchMode &&
                        !AppSettings.useLegacyNavBar.value)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: IgnorePointer(
                          child: Container(
                            height: 100,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  theme.colorScheme.surface.withValues(
                                    alpha: 0,
                                  ),
                                  theme.colorScheme.surface,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    SafeArea(
                      child: Stack(
                        children: [
                          if (!controller.isSearchMode &&
                              !AppSettings.useLegacyNavBar.value)
                            Positioned(
                              left: 32,
                              right: 32,
                              bottom: 16,
                              child: ChatListBottomNavbar(controller, fab: fab),
                            ),
                          Positioned(
                            left: modern ? 32 : 16,
                            right: modern ? 32 : 16,
                            bottom: modern ? 84 : 16,
                            child: ValueListenableBuilder<String?>(
                              valueListenable:
                                  LiveKitCallManager().currentCallRoomId,
                              builder: (context, roomId, _) => roomId == null
                                  ? const SizedBox.shrink()
                                  : MiniLiveKitCallControls(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                floatingActionButton:
                    !controller.isSearchMode &&
                        controller.activeSpaceId == null &&
                        AppSettings.useLegacyNavBar.value
                    ? fab
                    : const SizedBox.shrink(),
                floatingActionButtonLocation:
                    FloatingActionButtonLocation.endFloat,
                bottomNavigationBar:
                    !controller.isSearchMode &&
                        AppSettings.useLegacyNavBar.value
                    ? ChatListLegacyBottomNavbar(controller)
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
