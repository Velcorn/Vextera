import 'package:flutter/services.dart';

import 'package:emojis/emoji.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:slugify/slugify.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/markdown_context_builder.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/msc4584_soft_ignore.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/widgets/mxc_image.dart';
import 'package:extera_next/utils/font_fallback.dart';
import '../../widgets/avatar.dart';
import '../../widgets/matrix.dart';
import 'command_hints.dart';

class _CachedEmoji {
  final Emoji emoji;
  final List<String> searchTerms;

  _CachedEmoji(this.emoji)
    : searchTerms = [
        emoji.name.toLowerCase(),
        emoji.shortName.toLowerCase(),
        ...emoji.keywords.map((k) => k.toLowerCase()),
      ];

  int _shortNameRank(String search) {
    final shortName = emoji.shortName.toLowerCase();
    if (shortName == search) return 0;
    if (shortName.startsWith(search)) return 1;
    return 2;
  }

  int compareMatch(_CachedEmoji other, String search) {
    final rankOrder = _shortNameRank(
      search,
    ).compareTo(other._shortNameRank(search));
    if (rankOrder != 0) return rankOrder;

    final index = emoji.name.indexOf(search);
    final otherIndex = other.emoji.name.indexOf(search);
    if (index == otherIndex) return 0;
    if (index == -1) return 1;
    if (otherIndex == -1) return -1;
    return index.compareTo(otherIndex);
  }
}

class InputBar extends StatelessWidget {
  final Room room;
  final int? minLines;
  final int? maxLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<Uint8List?>? onSubmitImage;
  final FocusNode? focusNode;
  final TextEditingController? controller;
  final InputDecoration decoration;
  final ValueChanged<String>? onChanged;
  final bool readOnly;

  /// Set to true while the suggestion list is shown, so key handling on the
  /// [focusNode] can leave arrow keys, Enter and Escape to the list.
  final ValueNotifier<bool>? suggestionsVisible;

  static List<_CachedEmoji>? _cachedEmojis;
  static List<_CachedEmoji> get _allEmojis =>
      _cachedEmojis ??= Emoji.all().map((e) => _CachedEmoji(e)).toList();

  const InputBar({
    required this.room,
    this.minLines,
    this.maxLines,
    this.keyboardType,
    this.onSubmitted,
    this.onSubmitImage,
    this.focusNode,
    this.controller,
    required this.decoration,
    this.onChanged,
    this.textInputAction,
    this.readOnly = false,
    this.suggestionsVisible,
    super.key,
  });

  List<Map<String, String?>> getSuggestions(TextEditingValue text) {
    if (text.selection.baseOffset != text.selection.extentOffset ||
        text.selection.baseOffset < 0) {
      return []; // no entries if there is selected text
    }
    final searchText = text.text.substring(0, text.selection.baseOffset);
    final ret = <Map<String, String?>>[];
    const maxResults = 30;

    final commandMatch = RegExp(r'^/(\w*)$').firstMatch(searchText);
    if (commandMatch != null) {
      final commandSearch = commandMatch[1]!.toLowerCase();
      for (final command in room.client.commands.keys) {
        if (command.contains(commandSearch)) {
          ret.add({'type': 'command', 'name': command});
        }

        if (ret.length > maxResults) return ret;
      }
    }
    final emojiMatch = RegExp(
      r'(?:\s|^):(?:([-\w]+)~)?([-\w]+)$',
      unicode: true,
    ).firstMatch(searchText);
    if (emojiMatch != null) {
      final packSearch = emojiMatch[1];
      final emoteSearch = emojiMatch[2]!.toLowerCase();
      final emotePacks = room.getImagePacks(ImagePackUsage.emoticon);
      if (packSearch == null || packSearch.isEmpty) {
        for (final pack in emotePacks.entries) {
          for (final emote in pack.value.images.entries) {
            if (emote.key.toLowerCase().contains(emoteSearch)) {
              ret.add({
                'type': 'emote',
                'name': emote.key,
                'pack': pack.key,
                'pack_avatar_url': pack.value.pack.avatarUrl?.toString(),
                'pack_display_name': pack.value.pack.displayName ?? pack.key,
                'mxc': emote.value.url.toString(),
              });
            }
            if (ret.length > maxResults) {
              break;
            }
          }
          if (ret.length > maxResults) {
            break;
          }
        }
      } else if (emotePacks[packSearch] != null) {
        for (final emote in emotePacks[packSearch]!.images.entries) {
          if (emote.key.toLowerCase().contains(emoteSearch)) {
            ret.add({
              'type': 'emote',
              'name': emote.key,
              'pack': packSearch,
              'pack_avatar_url': emotePacks[packSearch]!.pack.avatarUrl
                  ?.toString(),
              'pack_display_name':
                  emotePacks[packSearch]!.pack.displayName ?? packSearch,
              'mxc': emote.value.url.toString(),
            });
          }
          if (ret.length > maxResults) {
            break;
          }
        }
      }

      // aside of emote packs, also propose normal (tm) unicode emojis
      final matchingUnicodeEmojis = _allEmojis
          .where(
            (emoji) =>
                emoji.searchTerms.any((term) => term.contains(emoteSearch)),
          )
          .toList();

      matchingUnicodeEmojis.sort((a, b) => a.compareMatch(b, emoteSearch));
      for (final emoji in matchingUnicodeEmojis) {
        ret.add({
          'type': 'emoji',
          'emoji': emoji.emoji.char,
          'label': emoji.emoji.name,
        });
        if (ret.length > maxResults) {
          break;
        }
      }
    }
    final userMatch = RegExp(
      r'(?:\s|^)@([^ \[\]]+)$',
      unicode: true,
    ).firstMatch(searchText);
    if (userMatch != null) {
      final userSearch = userMatch[1]!.toLowerCase();
      final participants = room.getParticipants();
      participants.removeWhere(
        (user) =>
            room.client.ignoredUsers.contains(user.id) ||
            room.client.shouldHideSoftIgnoredUser(user.id),
      );
      for (final user in participants) {
        if ((user.displayName != null &&
                (user.displayName!.toLowerCase().contains(userSearch) ||
                    slugify(
                      user.displayName!.toLowerCase(),
                    ).contains(userSearch))) ||
            user.id.localpart!.toLowerCase().contains(userSearch)) {
          ret.add({
            'type': 'user',
            'mxid': user.id,
            'mention': user.id,
            'displayname': user.displayName,
            'avatar_url': user.avatarUrl?.toString(),
          });
        }
        if (ret.length > maxResults) {
          break;
        }
      }
    }
    final roomMatch = RegExp(
      r'(?:\s|^)#([^ \[\]]+)$',
      unicode: true,
    ).firstMatch(searchText);
    if (roomMatch != null) {
      final roomSearch = roomMatch[1]!.toLowerCase();
      for (final r in room.client.rooms) {
        if (r.getState(EventTypes.RoomTombstone) != null) {
          continue; // we don't care about tombstoned rooms
        }
        final state = r.getState(EventTypes.RoomCanonicalAlias);
        if ((state != null &&
                ((state.content['alias'] is String &&
                        state.content
                            .tryGet<String>('alias')!
                            .split(':')[0]
                            .toLowerCase()
                            .contains(roomSearch)) ||
                    (state.content['alt_aliases'] is List &&
                        (state.content['alt_aliases'] as List).any(
                          (l) =>
                              l is String &&
                              l.localpart!.toLowerCase().contains(roomSearch),
                        )))) ||
            (r.name.toLowerCase().contains(roomSearch))) {
          ret.add({
            'type': 'room',
            'mxid': (r.canonicalAlias.isNotEmpty) ? r.canonicalAlias : r.id,
            'displayname': r.getLocalizedDisplayname(),
            'avatar_url': r.avatar?.toString(),
          });
        }
        if (ret.length > maxResults) {
          break;
        }
      }
    }
    return ret;
  }

  Widget buildSuggestion(
    BuildContext context,
    Map<String, String?> suggestion,
    void Function(Map<String, String?>) onSelected,
    Client? client,
    bool highlighted,
  ) {
    final theme = Theme.of(context);
    const size = 30.0;
    final selectedTileColor = theme.colorScheme.surfaceContainerHighest;
    if (suggestion['type'] == 'command') {
      final command = suggestion['name']!;
      final hint = commandHint(L10n.of(context), command);
      return Tooltip(
        message: hint,
        waitDuration: const Duration(days: 1), // don't show on hover
        child: ListTile(
          onTap: () => onSelected(suggestion),
          selected: highlighted,
          selectedTileColor: selectedTileColor,
          title: Text(
            commandExample(command),
            style: TextStyle(
              fontFamily: AppSettings.monospaceFont.value,
              fontFamilyFallback: FontFallback.of(
                AppSettings.monospaceFallbackFonts.value,
              ),
            ),
          ),
          subtitle: Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ),
      );
    }
    if (suggestion['type'] == 'emoji') {
      final label = suggestion['label']!;
      return Tooltip(
        message: label,
        waitDuration: const Duration(days: 1), // don't show on hover
        child: ListTile(
          onTap: () => onSelected(suggestion),
          selected: highlighted,
          selectedTileColor: selectedTileColor,
          leading: SizedBox.square(
            dimension: size,
            child: Text(
              suggestion['emoji']!,
              style: const TextStyle(fontSize: 16),
            ),
          ),
          title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    if (suggestion['type'] == 'emote') {
      return ListTile(
        onTap: () => onSelected(suggestion),
        selected: highlighted,
        selectedTileColor: selectedTileColor,
        leading: MxcImage(
          // ensure proper ordering ...
          key: ValueKey(suggestion['name']),
          uri: suggestion['mxc'] is String
              ? Uri.parse(suggestion['mxc'] ?? '')
              : null,
          width: size,
          height: size,
          isThumbnail: false,
        ),
        title: Row(
          crossAxisAlignment: .center,
          children: <Widget>[
            Expanded(child: Text(suggestion['name']!)),
            Align(
              alignment: Alignment.centerRight,
              child: Opacity(
                opacity: suggestion['pack_avatar_url'] != null ? 0.8 : 0.5,
                child: suggestion['pack_avatar_url'] != null
                    ? Avatar(
                        mxContent: Uri.tryParse(
                          suggestion.tryGet<String>('pack_avatar_url') ?? '',
                        ),
                        name: suggestion.tryGet<String>('pack_display_name'),
                        size: size * 0.9,
                        client: client,
                      )
                    : Text(suggestion['pack_display_name']!),
              ),
            ),
          ],
        ),
      );
    }
    if (suggestion['type'] == 'user' || suggestion['type'] == 'room') {
      final url = Uri.parse(suggestion['avatar_url'] ?? '');
      return ListTile(
        onTap: () => onSelected(suggestion),
        selected: highlighted,
        selectedTileColor: selectedTileColor,
        leading: Avatar(
          mxContent: url,
          name:
              suggestion.tryGet<String>('displayname') ??
              suggestion.tryGet<String>('mxid'),
          size: size,
          client: client,
        ),
        title: Text(suggestion['displayname'] ?? suggestion['mxid']!),
        subtitle:
            suggestion.containsKey('displayname') &&
                suggestion['displayname'] != suggestion['mxid']!
            ? Text(suggestion['mxid']!)
            : null,
      );
    }
    return const SizedBox.shrink();
  }

  String insertSuggestion(Map<String, String?> suggestion) {
    final replaceText = controller!.text.substring(
      0,
      controller!.selection.baseOffset,
    );
    var startText = '';
    var afterText = controller!.text.substring(
      controller!.selection.baseOffset,
    );
    // the inserted text already ends with a space
    if (afterText.startsWith(' ')) afterText = afterText.substring(1);
    var insertText = '';
    if (suggestion['type'] == 'command') {
      insertText = '${suggestion['name']!} ';
      startText = replaceText.replaceAllMapped(
        RegExp(r'^(/\w*)$'),
        (Match m) => '/$insertText',
      );
    }
    if (suggestion['type'] == 'emoji') {
      insertText = '${suggestion['emoji']!} ';
      startText = replaceText.replaceAllMapped(
        RegExp(r'(\s|^):(?:[-\w]+~)?[-\w]+$', unicode: true),
        (Match m) => '${m[1]}$insertText',
      );
    }
    if (suggestion['type'] == 'emote') {
      var isUnique = true;
      final insertEmote = suggestion['name'];
      final insertPack = suggestion['pack'];
      final emotePacks = room.getImagePacks(ImagePackUsage.emoticon);
      for (final pack in emotePacks.entries) {
        if (pack.key == insertPack) {
          continue;
        }
        for (final emote in pack.value.images.entries) {
          if (emote.key == insertEmote) {
            isUnique = false;
            break;
          }
        }
        if (!isUnique) {
          break;
        }
      }
      insertText = ':${isUnique ? '' : '${insertPack!}~'}$insertEmote: ';
      startText = replaceText.replaceAllMapped(
        RegExp(r'(\s|^)(:(?:[-\w]+~)?[-\w]+)$'),
        (Match m) => '${m[1]}$insertText',
      );
    }
    if (suggestion['type'] == 'user') {
      insertText = '${suggestion['mention']!} ';
      startText = replaceText.replaceAllMapped(
        RegExp(r'(?<=\s|^)@([^ \[\]]+)$', unicode: true),
        (Match m) => insertText,
      );
    }
    if (suggestion['type'] == 'room') {
      insertText = '${suggestion['mxid']!} ';
      startText = replaceText.replaceAllMapped(
        RegExp(r'(\s|^)(#[^ \[\]]+)$', unicode: true),
        (Match m) => '${m[1]}$insertText',
      );
    }

    return startText + afterText;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ValueNotifier<int>? highlight;
    return Autocomplete<Map<String, String?>>(
      key: Key('chat_input_field'),
      focusNode: focusNode,
      textEditingController: controller,
      optionsBuilder: getSuggestions,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) =>
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (node, event) => _handleSuggestionKey(
              node.context!,
              event,
              onFieldSubmitted,
              highlight?.value,
            ),
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              readOnly: readOnly,
              onEditingComplete: () {
                // To not lose focus on iOS:
                // https://github.com/krille-chan/fluffychat/issues/2784
              },
              contextMenuBuilder: (c, e) => MarkdownContextBuilder(
                editableTextState: e,
                controller: controller,
              ),
              contentInsertionConfiguration: ContentInsertionConfiguration(
                onContentInserted: (KeyboardInsertedContent content) {
                  final data = content.data;
                  if (data == null) return;

                  final file = MatrixFile(
                    mimeType: content.mimeType,
                    bytes: data,
                    name: content.uri.split('/').last,
                  );
                  room.sendFileEvent(file, shrinkImageMaxDimension: 1600);
                },
              ),
              minLines: minLines,
              maxLines: maxLines,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              autofocus: false,
              spellCheckConfiguration: PlatformInfos.supportsSpellCheck
                  ? const SpellCheckConfiguration()
                  : null,
              inputFormatters: [
                LengthLimitingTextInputFormatter((maxPDUSize / 3).floor()),
              ],
              onSubmitted: (text) {
                // fix for library for now
                // it sets the types for the callback incorrectly
                onSubmitted!(text);
              },
              maxLength: AppSettings.textMessageMaxLength.value,
              decoration: decoration,
              onChanged: (text) {
                // fix for the library for now
                // it sets the types for the callback incorrectly
                onChanged!(text);
              },
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
      optionsViewBuilder: (c, onSelected, s) {
        highlight = c
            .getInheritedWidgetOfExactType<AutocompleteHighlightedOption>()
            ?.notifier;
        final suggestions = s.toList();
        return _SuggestionsView(
          visible: suggestionsVisible,
          child: Material(
            elevation: theme.appBarTheme.scrolledUnderElevation ?? 4,
            shadowColor: theme.appBarTheme.shadowColor,
            borderRadius: BorderRadius.circular(AppConfig.borderRadius),
            clipBehavior: Clip.hardEdge,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < suggestions.length; i++)
                    Builder(
                      builder: (context) {
                        final highlighted =
                            AutocompleteHighlightedOption.of(context) == i;
                        if (highlighted) {
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _ensureVisible(context),
                          );
                        }
                        return buildSuggestion(
                          c,
                          suggestions[i],
                          onSelected,
                          Matrix.of(context).client,
                          highlighted,
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
      displayStringForOption: insertSuggestion,
      optionsViewOpenDirection: OptionsViewOpenDirection.up,
    );
  }

  static void _ensureVisible(BuildContext context) {
    if (!context.mounted) return;
    Scrollable.ensureVisible(context, alignment: 0.5);
  }

  /// Keys the open suggestion list uses. Shift+Enter still inserts a line
  /// break.
  static bool isSuggestionKey(LogicalKeyboardKey key) => switch (key) {
    LogicalKeyboardKey.enter ||
    LogicalKeyboardKey.numpadEnter => !HardwareKeyboard.instance.isShiftPressed,
    LogicalKeyboardKey.arrowUp ||
    LogicalKeyboardKey.arrowDown ||
    LogicalKeyboardKey.escape => true,
    _ => false,
  };

  /// Arrow Up wraps at the first row where [Autocomplete] normally stops.
  KeyEventResult _handleSuggestionKey(
    BuildContext context,
    KeyEvent event,
    VoidCallback onFieldSubmitted,
    int? highlightedIndex,
  ) {
    if (suggestionsVisible?.value != true ||
        event is! KeyDownEvent ||
        !isSuggestionKey(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        onFieldSubmitted();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp
          when highlightedIndex == 0 &&
              const SingleActivator(
                LogicalKeyboardKey.arrowUp,
              ).accepts(event, HardwareKeyboard.instance):
        Actions.invoke(context, const AutocompleteLastOptionIntent());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        Actions.maybeInvoke(context, const DismissIntent());
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }
}

/// Reports whether the suggestion list is shown: the options view is only
/// built while it is visible.
class _SuggestionsView extends StatefulWidget {
  final ValueNotifier<bool>? visible;
  final Widget child;

  const _SuggestionsView({required this.visible, required this.child});

  @override
  State<_SuggestionsView> createState() => _SuggestionsViewState();
}

class _SuggestionsViewState extends State<_SuggestionsView> {
  @override
  void initState() {
    super.initState();
    widget.visible?.value = true;
  }

  @override
  void dispose() {
    widget.visible?.value = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
