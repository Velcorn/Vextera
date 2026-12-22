import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';

import 'package:extera_next/pages/chat/chat_scroll_anchor.dart';

int inits = 0;

class _Tile extends StatefulWidget {
  const _Tile(this.id, {super.key});
  final String id;
  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  @override
  void initState() {
    super.initState();
    inits++;
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 80, child: Text(widget.id));
}

class _ChatList extends StatefulWidget {
  const _ChatList();

  @override
  State<_ChatList> createState() => _ChatListState();
}

class _ChatListState extends State<_ChatList> {
  final controller = ScrollController();
  List<String> events = [for (var i = 0; i < 60; i++) 'e$i'];
  String? anchor;
  bool scrolledUp = false;
  final waiter = ScrollAnchorWaiter();
  int get newCount => anchor == null ? 0 : events.indexOf(anchor!);
  void add(String s) => setState(() => events = [s, ...events]);
  void updateScroll() {
    final p = controller.position;
    if (p.pixels > p.minScrollExtent && !scrolledUp) {
      scrolledUp = true;
      anchor ??= events.first;
    } else if (p.pixels <= p.minScrollExtent && scrolledUp) {
      scrolledUp = false;
      if (newCount == 0) {
        anchor = null;
      } else {
        final saved = anchor;
        waiter.wait(
          controller,
          canRun: () => mounted && !scrolledUp && anchor == saved,
          onIdle: () => setState(() => anchor = null),
        );
      }
      rebuild();
    }
  }

  void rebuild() => setState(() {});

  @override
  void initState() {
    super.initState();
    controller.addListener(updateScroll);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final newCount = this.newCount;
    return CustomScrollView(
      controller: controller,
      reverse: true,
      center: const ValueKey('center'),
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 60)),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (_, i) => _Tile(
              events[newCount - 1 - i],
              key: ValueKey(events[newCount - 1 - i]),
            ),
            childCount: newCount,
            findChildIndexCallback: (k) {
              final x = events.indexOf((k as ValueKey<String>).value);
              return preCenterChildIndex(x, newCount);
            },
          ),
        ),
        SliverList(
          key: const ValueKey('center'),
          delegate: SliverChildBuilderDelegate(
            (_, i) => _Tile(
              events[newCount + i],
              key: ValueKey(events[newCount + i]),
            ),
            childCount: events.length - newCount,
            findChildIndexCallback: (k) {
              final x = events.indexOf((k as ValueKey<String>).value);
              return x < newCount ? null : x - newCount;
            },
          ),
        ),
      ],
    );
  }
}

Future<_ChatListState> _prepare(WidgetTester tester, int count) async {
  await tester.pumpWidget(const MaterialApp(home: _ChatList()));
  final state = tester.state<_ChatListState>(find.byType(_ChatList));
  final controller = state.controller;
  controller.jumpTo(controller.position.minScrollExtent);
  await tester.pump();
  controller.jumpTo(600);
  await tester.pump();
  for (var i = 0; i < count; i++) {
    state.add('new$i');
    await tester.pump();
  }
  expect(state.anchor, 'e0');
  expect(state.newCount, count);
  return state;
}

void main() {
  for (final count in [0, 1, 5]) {
    testWidgets('fling to bottom with $count new messages', (tester) async {
      final state = await _prepare(tester, count);
      final position = state.controller.position;
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -300),
        4000,
      );
      for (var frame = 0; frame < 120; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          position.minScrollExtent - position.pixels,
          lessThanOrEqualTo(0.5),
          reason: 'frame $frame',
        );
      }
      expect(state.anchor, isNull);
      expect(position.pixels, position.minScrollExtent);
    });
  }

  testWidgets('rebuilding preserves pre-center tiles', (tester) async {
    final state = await _prepare(tester, 4);
    state.controller.jumpTo(-200);
    await tester.pump();
    expect(find.text('new0'), findsOneWidget);
    inits = 0;
    for (var i = 0; i < 5; i++) {
      state.rebuild();
      await tester.pump();
    }
    expect(inits, 0);
  });

  testWidgets('scrolling up before settling preserves the anchor', (
    tester,
  ) async {
    final state = await _prepare(tester, 5);
    final controller = state.controller;
    controller.jumpTo(controller.position.minScrollExtent);
    expect(state.scrolledUp, isFalse);
    controller.jumpTo(100);
    await tester.pumpAndSettle();
    expect(state.anchor, 'e0');
  });
}
