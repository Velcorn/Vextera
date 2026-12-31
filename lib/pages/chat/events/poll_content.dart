import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/poll_results.dart';
import 'package:extera_next/widgets/poll_bar.dart';

class PollWidget extends StatefulWidget {
  final Color color;
  final Color linkColor;
  final double fontSize;
  final Event event;
  final Timeline timeline;

  const PollWidget(
    this.event, {
    required this.color,
    required this.linkColor,
    required this.fontSize,
    required this.timeline,
    super.key,
  });

  @override
  State<StatefulWidget> createState() => PollWidgetState();
}

class PollWidgetState extends State<PollWidget> {
  List<String> selectedAnswers = [];
  List<String> originalVote = []; // Store the original vote to detect changes
  bool hasVoted = false;
  bool isLoading = false;
  bool isVotesLoading = true;
  StreamSubscription<Event>? subscription;

  @override
  void initState() {
    super.initState();
    _loadPollData();
  }

  Future<void> _loadPollData() async {
    subscription = PollResults.changes(widget.event).listen((_) {
      setState(_applyExistingVote);
    });
    await widget.event.fetchPollResponses(widget.timeline);
    if (!mounted) return;
    setState(() {
      isVotesLoading = false;
      _applyExistingVote();
    });
  }

  void _applyExistingVote() {
    if (hasVoted || selectedAnswers.isNotEmpty) return;
    final results = PollResults(
      widget.event,
      widget.timeline,
      widget.event.parsedPollEventContent.pollStartContent,
    );
    final answers = results.selections(widget.event.room.client.userID);
    if (answers == null) return;
    selectedAnswers = answers.toList();
    originalVote = List.from(selectedAnswers);
    hasVoted = true;
  }

  Future<void> _vote(List<String> answers) async {
    if (isLoading) return;

    setState(() {
      isLoading = true;
    });

    try {
      await widget.event.answerPoll(answers);
      if (!mounted) return;

      setState(() {
        selectedAnswers = answers;
        originalVote = List.from(answers); // Update original vote after voting
        hasVoted = true;
        isLoading = false;
        isVotesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        isLoading = false;
      });
      // Show error message
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to vote: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _onAnswerSelected(String answerId, bool selected) {
    final maxSelections =
        widget.event.parsedPollEventContent.pollStartContent.maxSelections;

    setState(() {
      if (maxSelections == 1) {
        // Single selection - replace current selection
        selectedAnswers = selected ? [answerId] : [];
      } else {
        // Multiple selection
        if (selected) {
          if (selectedAnswers.length < maxSelections) {
            selectedAnswers.add(answerId);
          }
        } else {
          selectedAnswers.remove(answerId);
        }
      }
    });
  }

  bool _isPollEnded() => widget.event.getPollHasBeenEnded(widget.timeline);

  // Check if the current selection is different from the original vote
  bool _hasSelectionChanged() {
    if (selectedAnswers.length != originalVote.length) return true;

    // Sort both lists to compare regardless of order
    final sortedSelected = List.from(selectedAnswers)..sort();
    final sortedOriginal = List.from(originalVote)..sort();

    for (var i = 0; i < sortedSelected.length; i++) {
      if (sortedSelected[i] != sortedOriginal[i]) return true;
    }

    return false;
  }

  @override
  void dispose() {
    subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final event = widget.event;
    final pollContent = event.parsedPollEventContent.pollStartContent;
    final question = pollContent.question.mText.isEmpty
        ? 'Poll'
        : pollContent.question.mText;
    final maxSelections = pollContent.maxSelections;
    final kind = pollContent.kind;

    final isEnded = _isPollEnded();
    final results = !isVotesLoading && (kind == PollKind.disclosed || isEnded)
        ? PollResults(event, widget.timeline, pollContent)
        : null;
    final canVote = !isEnded && !isLoading;
    final hasChanged = _hasSelectionChanged();

    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Question with Material 3 styling
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 16),
            child: Text(
              question,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: widget.fontSize + 1,
                color: widget.color,
                letterSpacing: 0.15,
              ),
            ),
          ),

          // answers
          if (isVotesLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            Column(
              children: [
                ...pollContent.answers.asMap().entries.map((entry) {
                  final index = entry.key;
                  final answer = entry.value;
                  final answerId = answer.id;
                  final answerText = answer.mText.isEmpty
                      ? 'Answer ${index + 1}'
                      : answer.mText;
                  final isSelected = selectedAnswers.contains(answerId);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: widget.color.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: canVote
                            ? () => _onAnswerSelected(answerId, !isSelected)
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              // Selection indicator
                              if (canVote) ...[
                                if (maxSelections == 1)
                                  Radio<bool>(
                                    value: true,
                                    groupValue: isSelected,
                                    onChanged: (_) => _onAnswerSelected(
                                      answerId,
                                      !isSelected,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  )
                                else
                                  Checkbox(
                                    value: isSelected,
                                    onChanged: (_) => _onAnswerSelected(
                                      answerId,
                                      !isSelected,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                const SizedBox(width: 8),
                              ] else if (isSelected) ...[
                                Icon(
                                  Icons.check_circle,
                                  color: theme.colorScheme.primary,
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                              ] else if (!canVote) ...[
                                const SizedBox(width: 4),
                              ],

                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            answerText,
                                            style: TextStyle(
                                              fontSize: widget.fontSize,
                                              color: widget.color,
                                              fontWeight: isSelected
                                                  ? FontWeight.w500
                                                  : FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                        if (results != null) ...[
                                          const SizedBox(width: 8),
                                          Text(
                                            '${results.count(answerId)} · ${results.percentage(answerId)}',
                                            style: TextStyle(
                                              fontSize: widget.fontSize - 2,
                                              color: theme.colorScheme.primary,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (results != null) ...[
                                      const SizedBox(height: 8),
                                      PollBar(results.fraction(answerId)),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),

          const SizedBox(height: 8),

          // Vote button and info
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (canVote && selectedAnswers.isNotEmpty)
                // Show "Change Vote" button only when selection has changed
                if (!hasVoted || (hasVoted && hasChanged))
                  FilledButton.icon(
                    onPressed: isLoading ? null : () => _vote(selectedAnswers),
                    icon: isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            hasVoted ? Icons.edit : Icons.how_to_vote,
                            size: 18,
                          ),
                    label: Text(
                      hasVoted
                          ? L10n.of(context).changeVote
                          : L10n.of(context).vote,
                    ),
                  ),

              Text(
                [
                  if (results != null)
                    L10n.of(context).voterCount(results.total),
                  kind == PollKind.disclosed
                      ? L10n.of(context).publicPoll
                      : L10n.of(context).anonymousPoll,
                  if (maxSelections > 1) L10n.of(context).multipleChoice,
                  if (isEnded) L10n.of(context).endedPoll,
                ].join(' · '),
                style: TextStyle(
                  fontSize: widget.fontSize - 2,
                  color: widget.color.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),

          if (selectedAnswers.isNotEmpty && maxSelections > 1)
            Padding(
              padding: const EdgeInsets.only(top: 12, left: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 16,
                    color: widget.color.withValues(alpha: 0.6),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    L10n.of(
                      context,
                    ).choicesSelected(selectedAnswers.length, maxSelections),
                    style: TextStyle(
                      fontSize: widget.fontSize - 1,
                      color: widget.color.withValues(alpha: 0.7),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
