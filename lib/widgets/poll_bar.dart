import 'package:material_ui/material_ui.dart';

class PollBar extends StatelessWidget {
  final double fraction;
  final double height;

  const PollBar(this.fraction, {super.key, this.height = 4});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return LinearProgressIndicator(
      value: fraction,
      minHeight: height,
      borderRadius: BorderRadius.circular(height),
      stopIndicatorRadius: 0,
      trackGap: 0,
      color: color,
      backgroundColor: color.withValues(alpha: 0.14),
    );
  }
}
