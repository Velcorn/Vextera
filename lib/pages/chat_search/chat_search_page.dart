import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/pages/chat_search/chat_search_engine.dart';
import 'package:extera_next/pages/chat_search/chat_search_filter.dart';
import 'package:extera_next/pages/chat_search/chat_search_view.dart';
import 'package:extera_next/widgets/matrix.dart';

class ChatSearchPage extends StatefulWidget {
  final String roomId;
  const ChatSearchPage({required this.roomId, super.key});

  @override
  ChatSearchController createState() => ChatSearchController();
}

class ChatSearchController extends State<ChatSearchPage>
    with SingleTickerProviderStateMixin {
  Room? get room =>
      Matrix.of(context).client.getRoomById(RoomId(widget.roomId));

  final TextEditingController searchController = TextEditingController();
  late final TabController tabController;

  ChatSearchFilter filter = ChatSearchFilter();
  int tab = 0;
  int searchId = 0;
  int _generation = 0;
  String query = '';
  SearchToken? token;
  Stream<(List<Event>, String?)>? results;
  final members = ValueNotifier(<String, User>{});
  bool _requested = false;
  static const _memberships = [Membership.join, Membership.leave];

  Future<void> loadMembers() async {
    if (_requested) return;
    _requested = true;
    final current = room!;
    members.value = {
      for (final user in current.getParticipants(_memberships)) user.id: user,
    };
    try {
      final users = await current.requestParticipants(
        _memberships,
        false,
        null,
        true,
      );
      if (mounted) {
        members.value = {
          ...members.value,
          for (final user in users) user.id: user,
        };
      }
    } catch (_) {
      // Keep cached members available offline.
      _requested = false;
    }
  }

  void _editing() {
    final next = activeSearchToken(
      searchController.text,
      searchController.selection.extentOffset,
    );
    final visible = next?.key == 'has' && tab != 0 ? null : next;
    if (visible == token) return;
    if (visible?.key == 'from') unawaited(loadMembers());
    setState(() => token = visible);
  }

  void apply(ChatSearchFilter next, {bool consume = false}) {
    final word = token;
    if (consume && word != null) {
      final text = searchController.text.replaceRange(word.start, word.end, '');
      searchController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: word.start),
      );
    }
    filter = next;
    restartSearch();
  }

  void restartSearch() {
    token = null;
    query = searchController.text.trim();
    startSearch();
  }

  void startSearch({String? prevBatch, List<Event>? previousSearchResult}) {
    if (prevBatch == null) searchId++;
    final generation = ++_generation;
    final current = room!;
    final selected = filter;
    final index = tab;
    final matches = _matcher(selected, index, query);
    setState(() {
      results = index == 0 && query.isEmpty && selected.isEmpty
          ? null
          : searchPages(
              room: current,
              fetch: (batch) => fetchSearchPage(current, batch, matches),
              matches: matches,
              prevBatch: prevBatch,
              previous: previousSearchResult ?? const [],
              notBefore: selected.notBefore,
              isCancelled: () => !mounted || generation != _generation,
            );
    });
  }

  void _onTabChanged() {
    if (tab == tabController.index) return;
    tab = tabController.index;
    restartSearch();
  }

  @override
  void initState() {
    super.initState();
    tabController = TabController(length: 3, vsync: this)
      ..addListener(_onTabChanged);
    searchController.addListener(_editing);
  }

  @override
  void dispose() {
    members.dispose();
    tabController.dispose();
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChatSearchView(this);
}

bool Function(Event) _matcher(
  ChatSearchFilter selected,
  int index,
  String text,
) => (event) {
  if (!selected.matches(
    event,
    index == 0 ? text : '',
    includeHas: index == 0,
  )) {
    return false;
  }
  return switch (index) {
    1 =>
      event.messageType == MessageTypes.Image ||
          event.messageType == MessageTypes.Video,
    2 => hasContent(event, SearchHas.file),
    _ => true,
  };
};
