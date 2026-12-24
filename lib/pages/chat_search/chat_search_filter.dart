import 'package:matrix/matrix.dart';

enum SearchHas { link, image, video, file, voice }

final _link = RegExp(r'https?://|www\.', caseSensitive: false);
final _quote = RegExp(r'^(?:>[^\n]*\n)+\r?\n');
final _token = RegExp(
  r'(?:^|(?<=\s))(from|has|before|after|on):(\S*)',
  caseSensitive: false,
);

typedef SearchToken = ({String key, String value, int start, int end});

SearchToken? activeSearchToken(String text, int cursor) {
  for (final match in _token.allMatches(text)) {
    if (cursor >= match.start && cursor <= match.end) {
      return (
        key: match[1]!.toLowerCase(),
        value: match[2]!,
        start: match.start,
        end: match.end,
      );
    }
  }
  return null;
}

DateTime? parseSearchDate(String value, DateTime now) {
  switch (value.toLowerCase()) {
    case 'today':
      return DateTime(now.year, now.month, now.day);
    case 'yesterday':
      return DateTime(now.year, now.month, now.day - 1);
  }
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final date = DateTime.tryParse(value);
  return date?.toIso8601String().split('T').first == value ? date : null;
}

DateTime _tomorrow(DateTime day) => DateTime(day.year, day.month, day.day + 1);

bool hasContent(Event event, SearchHas kind) {
  final audio = event.messageType == MessageTypes.Audio;
  final voice = audio && event.content.containsKey('org.matrix.msc3245.voice');
  return switch (kind) {
    SearchHas.link => _link.hasMatch(event.body.replaceFirst(_quote, '')),
    SearchHas.image =>
      event.type == EventTypes.Sticker ||
          event.messageType == MessageTypes.Image,
    SearchHas.video => event.messageType == MessageTypes.Video,
    SearchHas.file =>
      event.messageType == MessageTypes.File || (audio && !voice),
    SearchHas.voice => voice,
  };
}

class ChatSearchFilter {
  final Set<String> senders;
  final Set<SearchHas> has;
  final DateTime? before, after, on;

  ChatSearchFilter({
    Set<String> senders = const {},
    Set<SearchHas> has = const {},
    this.before,
    this.after,
    this.on,
  }) : assert(on == null || (before == null && after == null)),
       senders = Set.unmodifiable(senders),
       has = Set.unmodifiable(has);

  bool get isEmpty =>
      senders.isEmpty &&
      has.isEmpty &&
      before == null &&
      after == null &&
      on == null;
  DateTime? get notBefore => after == null ? on : _tomorrow(after!);

  ChatSearchFilter copyWith({Set<String>? senders, Set<SearchHas>? has}) =>
      ChatSearchFilter(
        senders: senders ?? this.senders,
        has: has ?? this.has,
        before: before,
        after: after,
        on: on,
      );

  ChatSearchFilter withDate(String key, DateTime? date) {
    final day = date == null ? null : DateTime(date.year, date.month, date.day);
    return ChatSearchFilter(
      senders: senders,
      has: has,
      before: key == 'before'
          ? day
          : key == 'on'
          ? null
          : before,
      after: key == 'after'
          ? day
          : key == 'on'
          ? null
          : after,
      on: key == 'on' ? day : null,
    );
  }

  bool matches(Event event, String text, {bool includeHas = true}) {
    if ((event.type != EventTypes.Message &&
            event.type != EventTypes.Sticker) ||
        event.redacted) {
      return false;
    }
    if (senders.isNotEmpty && !senders.contains(event.senderId)) return false;
    final start = notBefore;
    final end = on == null ? before : _tomorrow(on!);
    if (start != null && event.originServerTs.isBefore(start)) return false;
    if (end != null && !event.originServerTs.isBefore(end)) return false;
    final query = text.trim().toLowerCase();
    if (query.isEmpty
        ? event.relationshipType == RelationshipTypes.edit
        : !event.body.toLowerCase().contains(query)) {
      return false;
    }
    return !includeHas || has.every((kind) => hasContent(event, kind));
  }
}
