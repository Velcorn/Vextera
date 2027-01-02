import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/adaptive_bottom_sheet.dart';
import 'package:extera_next/utils/poll_results.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/poll_bar.dart';

/// Shows a dialog with detailed poll results
///
/// For disclosed polls, shows results immediately
/// For undisclosed polls, only shows results after poll ends
/// Voter names are only shown for disclosed polls or ended disclosed polls
Future<void> showPollResultsDialog(
  BuildContext context,
  Event pollEvent, {
  Timeline? timeline,
}) async {
  final pollContent = pollEvent.parsedPollEventContent.pollStartContent;
  final isDisclosed = pollContent.kind == PollKind.disclosed;

  if (timeline == null) return;
  await pollEvent.fetchPollResponses(timeline);
  if (!context.mounted) return;
  final isEnded = pollEvent.getPollHasBeenEnded(timeline);
  final shouldShowResults = isDisclosed || isEnded;
  if (!shouldShowResults) {
    // Poll is undisclosed and not ended yet
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(L10n.of(context).pollResultsAreHidden)),
    );
    return;
  }

  final changes = PollResults.changes(pollEvent);
  showAdaptiveBottomSheet(
    context: context,
    useRootNavigator: false,
    builder: (context) => StreamBuilder<Event>(
      stream: changes,
      builder: (context, _) => _PollResultsDialog(
        pollEvent: pollEvent,
        answers: pollContent.answers,
        results: PollResults(pollEvent, timeline, pollContent),
        showVoters: isDisclosed,
        isEnded: pollEvent.getPollHasBeenEnded(timeline),
      ),
    ),
  );
}

class _PollResultsDialog extends StatelessWidget {
  final Event pollEvent;
  final List<PollAnswer> answers;
  final PollResults results;
  final bool showVoters;
  final bool isEnded;

  const _PollResultsDialog({
    required this.pollEvent,
    required this.answers,
    required this.results,
    required this.showVoters,
    required this.isEnded,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final questionText =
        pollEvent.parsedPollEventContent.pollStartContent.question.mText;
    final question = questionText.isEmpty ? 'Poll' : questionText;

    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.of(context).pollResults),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        shrinkWrap: true,
        children: [
          Text(question, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            L10n.of(context).voterCount(results.total),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
          if (isEnded)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Material(
                borderRadius: BorderRadius.circular(AppConfig.borderRadius),
                clipBehavior: .hardEdge,
                color: theme.colorScheme.surfaceContainer,
                child: Padding(
                  padding: const .all(16),
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(
                        Icons.check_circle,
                        // size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      Text(
                        L10n.of(context).pollHasBeenEnded,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          const SizedBox(height: 12),

          for (final answer in answers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                borderRadius: BorderRadius.circular(16),
                color: theme.colorScheme.surfaceContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              answer.mText.isEmpty ? 'Answer' : answer.mText,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            results.percentage(answer.id),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      PollBar(results.fraction(answer.id), height: 6),
                      const SizedBox(height: 8),
                      Text(
                        L10n.of(context).voteCount(results.count(answer.id)),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (showVoters && results.count(answer.id) > 0)
                        _VoterChips(pollEvent, results.voters(answer.id)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _VoterChips extends StatefulWidget {
  final Event event;
  final List<String> voters;
  const _VoterChips(this.event, this.voters);

  @override
  State<_VoterChips> createState() => _VoterChipsState();
}

class _VoterChipsState extends State<_VoterChips> {
  bool expanded = false;
  static const limit = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pollEvent = widget.event;
    final voters = widget.voters;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ...(expanded ? voters : voters.take(limit)).map((userId) {
            final room = pollEvent.room;
            final cached = room
                .getState(EventTypes.RoomMember, userId)
                ?.asUser(room);
            return FutureBuilder<User?>(
              key: ValueKey(userId),
              initialData: cached,
              future: cached == null ? room.requestUser(UserId(userId)) : null,
              builder: (context, snapshot) {
                final user = cached ?? snapshot.data;
                final name = user?.displayName?.trim();
                final displayName =
                    name != null && name.isNotEmpty && name != userId
                    ? name
                    : userId.localpart ?? '';

                return Chip(
                  avatar: Avatar(
                    mxContent: user?.avatarUrl,
                    name: displayName,
                    size: 20,
                    client: pollEvent.room.client,
                  ),
                  label: Text(
                    displayName,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  color: WidgetStateProperty.all(
                    theme.colorScheme.surfaceContainerHighest,
                  ),
                );
              },
            );
          }),
          if (!expanded && voters.length > limit)
            ActionChip(
              label: Text('+${voters.length - limit}'),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onPressed: () => setState(() => expanded = true),
            ),
        ],
      ),
    );
  }
}
