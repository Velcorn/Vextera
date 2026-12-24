import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_search/chat_search_filter.dart';
import 'package:extera_next/pages/chat_search/chat_search_page.dart';
import 'package:extera_next/utils/adaptive_bottom_sheet.dart';

Map<SearchHas, String> _types(L10n l) => {
  SearchHas.link: l.link,
  SearchHas.image: l.searchFilterImage,
  SearchHas.video: l.searchFilterVideo,
  SearchHas.file: l.searchFilterFile,
  SearchHas.voice: l.searchFilterVoice,
};
Map<String, String> _dates(L10n l) => {
  'before': l.searchFilterBefore,
  'after': l.searchFilterAfter,
  'on': l.searchFilterOn,
};
Map<String, String> _dateChips(L10n l) => {
  'before': l.searchFilterBeforeChip,
  'after': l.searchFilterAfterChip,
  'on': l.searchFilterOnChip,
};
String _iso(DateTime date) => date.toIso8601String().split('T').first;
String _name(User user) => user.displayName ?? user.id;

List<User> _users(ChatSearchController c, String value) {
  final query = value.toLowerCase();
  return c.members.value.values
      .where(
        (user) =>
            _name(user).toLowerCase().contains(query) ||
            user.id.toLowerCase().contains(query),
      )
      .toList();
}

List<SearchHas> _kinds(L10n l, String value) => _types(l).entries
    .where(
      (e) =>
          e.key.name.contains(value.toLowerCase()) ||
          e.value.toLowerCase().contains(value.toLowerCase()),
    )
    .map((e) => e.key)
    .toList();

void submitSearch(ChatSearchController c) {
  final word = c.token;
  if (word != null) {
    final value = word.value.toLowerCase();
    switch (word.key) {
      case 'from':
        final users = _users(c, value);
        final user =
            users
                .where(
                  (u) =>
                      u.id.toLowerCase() == value ||
                      _name(u).toLowerCase() == value,
                )
                .singleOrNull ??
            users.singleOrNull;
        if (user != null) {
          return c.apply(
            c.filter.copyWith(senders: {...c.filter.senders, user.id}),
            consume: true,
          );
        }
      case 'has':
        final kind = _kinds(L10n.of(c.context), value).singleOrNull;
        if (kind != null) {
          return c.apply(
            c.filter.copyWith(has: {...c.filter.has, kind}),
            consume: true,
          );
        }
      default:
        final date = parseSearchDate(value, DateTime.now());
        if (date != null) {
          return c.apply(c.filter.withDate(word.key, date), consume: true);
        }
    }
  }
  c.restartSearch();
}

Future<void> _pick(
  ChatSearchController c,
  String key, {
  bool consume = false,
}) async {
  final create = c.room!.getState(EventTypes.RoomCreate);
  final date = await showDatePicker(
    context: c.context,
    firstDate: create is MatrixEvent ? create.originServerTs : DateTime(2014),
    lastDate: DateTime.now(),
  );
  if (date != null && c.mounted) {
    c.apply(c.filter.withDate(key, date), consume: consume);
  }
}

class ChatSearchFilterBar extends StatelessWidget {
  final ChatSearchController c;
  const ChatSearchFilterBar(this.c, {super.key});

  Widget _chip(String label, ChatSearchFilter next, L10n l) => InputChip(
    label: Text(label),
    selected: true,
    selectedColor: Theme.of(c.context).colorScheme.primaryContainer,
    visualDensity: VisualDensity.compact,
    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
    showCheckmark: false,
    deleteButtonTooltipMessage: '${l.remove} $label',
    onDeleted: () => c.apply(next),
  );

  Future<void> _sheet(String key, String title) async {
    if (key == 'from') c.loadMembers();
    final choice = await showAdaptiveBottomSheet<String>(
      context: c.context,
      builder: (_) => _Choices(c, key, title),
    );
    if (choice != null && c.mounted) await _pick(c, choice);
  }

  Widget _button(String key, String label) => ActionChip(
    visualDensity: VisualDensity.compact,
    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
    avatar: const Icon(Icons.add, size: 16),
    label: Text(label),
    onPressed: () => _sheet(key, label),
  );

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final f = c.filter;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        spacing: 8,
        children: [
          for (final id in f.senders)
            _chip(
              '${l.searchFilterFrom.toLowerCase()}: ${c.members.value[id]?.displayName ?? id}',
              f.copyWith(senders: {...f.senders}..remove(id)),
              l,
            ),
          if (c.tab == 0)
            for (final kind in f.has)
              _chip(
                '${l.searchFilterHas.toLowerCase()}: ${_types(l)[kind]!.toLowerCase()}',
                f.copyWith(has: {...f.has}..remove(kind)),
                l,
              ),
          for (final entry in {
            'before': f.before,
            'after': f.after,
            'on': f.on,
          }.entries)
            if (entry.value != null)
              _chip(
                '${_dateChips(l)[entry.key]}: ${_iso(entry.value!)}',
                f.withDate(entry.key, null),
                l,
              ),
          _button('from', l.searchFilterFrom),
          if (c.tab == 0) _button('has', l.searchFilterHas),
          _button('date', l.searchFilterDate),
        ],
      ),
    );
  }
}

class _Choices extends StatefulWidget {
  final ChatSearchController c;
  final String kind, title;
  const _Choices(this.c, this.kind, this.title);
  @override
  State<_Choices> createState() => _ChoicesState();
}

class _ChoicesState extends State<_Choices> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = widget.c;
    final f = c.filter;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (widget.kind == 'date')
                for (final date in _dates(l).entries)
                  ListTile(
                    title: Text(date.value),
                    trailing: Text('${date.key}:'),
                    onTap: () => Navigator.pop(context, date.key),
                  ),
              if (widget.kind == 'has')
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final type in _types(l).entries)
                        CheckboxListTile(
                          title: Text(type.value),
                          value: f.has.contains(type.key),
                          onChanged: (checked) {
                            final has = {...f.has};
                            checked == true
                                ? has.add(type.key)
                                : has.remove(type.key);
                            setState(() => c.apply(f.copyWith(has: has)));
                          },
                        ),
                    ],
                  ),
                ),
              if (widget.kind == 'from') ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    decoration: InputDecoration(hintText: l.search),
                    onChanged: (value) => setState(() => query = value),
                  ),
                ),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: c.members,
                    builder: (_, _, _) {
                      final users = _users(c, query);
                      return ListView.builder(
                        itemCount: users.length,
                        itemBuilder: (_, i) {
                          final user = users[i];
                          return CheckboxListTile(
                            title: Text(_name(user)),
                            subtitle: Text(user.id),
                            value: f.senders.contains(user.id),
                            onChanged: (checked) {
                              final ids = {...f.senders};
                              checked == true
                                  ? ids.add(user.id)
                                  : ids.remove(user.id);
                              setState(() => c.apply(f.copyWith(senders: ids)));
                            },
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class SearchSuggestions extends StatelessWidget {
  final ChatSearchController c;
  const SearchSuggestions(this.c, {super.key});
  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final word = c.token!;
    final now = DateTime.now();
    final date = parseSearchDate(word.value, now);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: word.key == 'from'
              ? ValueListenableBuilder(
                  valueListenable: c.members,
                  builder: (_, _, _) {
                    final users = _users(c, word.value);
                    return ListView.builder(
                      shrinkWrap: true,
                      itemCount: users.length,
                      itemBuilder: (context, i) {
                        final user = users[i];
                        return ListTile(
                          tileColor: i == 0
                              ? Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest
                              : null,
                          leading: CircleAvatar(
                            child: Text(
                              _name(user).characters.firstOrNull ?? '?',
                            ),
                          ),
                          title: Text(_name(user)),
                          subtitle: Text(user.id),
                          onTap: () => c.apply(
                            c.filter.copyWith(
                              senders: {...c.filter.senders, user.id},
                            ),
                            consume: true,
                          ),
                        );
                      },
                    );
                  },
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    if (word.key == 'has') ...[
                      for (final kind in _kinds(l, word.value))
                        ListTile(
                          title: Text(_types(l)[kind]!),
                          onTap: () => c.apply(
                            c.filter.copyWith(has: {...c.filter.has, kind}),
                            consume: true,
                          ),
                        ),
                    ] else ...[
                      for (final (label, day) in [
                        if (date != null) (_iso(date), date),
                        (l.today, now),
                        (
                          l.yesterday,
                          DateTime(now.year, now.month, now.day - 1),
                        ),
                      ])
                        ListTile(
                          title: Text(label),
                          onTap: () => c.apply(
                            c.filter.withDate(word.key, day),
                            consume: true,
                          ),
                        ),
                      ListTile(
                        title: Text(l.searchFilterPick),
                        onTap: () => _pick(c, word.key, consume: true),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
