import 'package:html/parser.dart' as html;
import 'package:linkify/linkify.dart';
import 'package:matrix/matrix.dart';

const sharedMediaPageSize = 300;

bool _isSharedMessage(Event event) =>
    event.type == EventTypes.Message &&
    !event.redacted &&
    event.relationshipType != RelationshipTypes.edit;

bool isSharedMediaEvent(Event event) =>
    _isSharedMessage(event) &&
    switch (event.messageType) {
      MessageTypes.Image ||
      MessageTypes.Video ||
      MessageTypes.File ||
      MessageTypes.Audio => true,
      MessageTypes.Text => SharedLink.fromEvent(event).isNotEmpty,
      _ => false,
    };

class SharedMediaResults {
  final media = <Event>[];
  final files = <Event>[];
  final links = <SharedLink>[];
  final voice = <Event>[];

  SharedMediaResults(Iterable<Event> events) {
    final unique = {for (final event in events) event.eventId: event};
    final sorted = unique.values.toList()
      ..sort((a, b) => b.originServerTs.compareTo(a.originServerTs));

    for (final event in sorted) {
      if (!_isSharedMessage(event)) continue;
      switch (event.messageType) {
        case MessageTypes.Image:
        case MessageTypes.Video:
          media.add(event);
        case MessageTypes.File:
          files.add(event);
        case MessageTypes.Audio:
          final isVoice = event.content.containsKey('org.matrix.msc3245.voice');
          (isVoice ? voice : files).add(event);
        case MessageTypes.Text:
          links.addAll(SharedLink.fromEvent(event));
      }
    }
  }
}

class SharedLink {
  final Event event;
  final Uri url;

  const SharedLink(this.event, this.url);

  String get title =>
      url.pathSegments.where((part) => part.isNotEmpty).lastOrNull ?? url.host;

  static Iterable<SharedLink> fromEvent(Event event) sync* {
    final urls = linkify(
      event.body,
      options: const LinkifyOptions(humanize: false),
    ).whereType<UrlElement>().map((element) => element.url);
    final formatted = event.formattedText;
    final hrefs = formatted.isEmpty
        ? const <String>[]
        : html
              .parseFragment(formatted)
              .querySelectorAll('a[href]')
              .map((element) => element.attributes['href']!);

    final seen = <Uri>{};
    for (final raw in [...hrefs, ...urls]) {
      final url = Uri.tryParse(raw);
      if (url == null ||
          !{'https', 'http'}.contains(url.scheme) ||
          url.host.isEmpty ||
          url.host == 'matrix.to' ||
          !seen.add(url)) {
        continue;
      }
      yield SharedLink(event, url);
    }
  }
}

String? sharedMediaDuration(Event event) {
  final milliseconds =
      event.infoMap.tryGet<int>('duration') ??
      event.content
          .tryGetMap<String, Object?>('org.matrix.msc1767.audio')
          ?.tryGet<int>('duration');
  if (milliseconds == null || milliseconds < 0) return null;
  final duration = Duration(milliseconds: milliseconds);
  return '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
}
