import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/ogg_opus_voice.dart';
import 'package:extera_next/utils/size_string.dart';

String? fileCategory(XFile file) =>
    (file.mimeType ?? lookupMimeType(file.name) ?? fallbackAudioMimeType(file))
        ?.split('/')
        .first;

class SendFileTiles extends StatefulWidget {
  final List<XFile> files;
  final VoidCallback? onAdd;
  final ValueChanged<int>? onRemove;
  final ValueChanged<int>? onEdit;

  const SendFileTiles({
    required this.files,
    required this.onAdd,
    required this.onRemove,
    required this.onEdit,
    super.key,
  });

  @override
  State<SendFileTiles> createState() => _SendFileTilesState();
}

class _SendFileTilesState extends State<SendFileTiles> {
  final _bytes = Map<XFile, Future<Uint8List>>.identity();
  final _sizes = Map<XFile, Future<int>>.identity();

  @override
  void didUpdateWidget(SendFileTiles oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = Set<XFile>.identity()..addAll(widget.files);
    _bytes.removeWhere((file, _) => !current.contains(file));
    _sizes.removeWhere((file, _) => !current.contains(file));
  }

  @override
  Widget build(BuildContext context) {
    final files = widget.files;
    final maxHeight = MediaQuery.sizeOf(context).height * .5;
    final add = L10n.of(context).addMore;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (files.length == 1 && fileCategory(files.single) == 'image') {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: math.min(width, maxHeight),
                width: width,
                child: _tile(0, width, large: true),
              ),
              TextButton.icon(
                onPressed: widget.onAdd,
                icon: const Icon(Icons.add),
                label: Text(add),
              ),
            ],
          );
        }
        final columns = width >= 480 ? 4 : 2;
        const gap = 10.0;
        final side = (width - gap * (columns - 1)) / columns;
        final height = math.max(124.0, side);
        final rows = files.length ~/ columns + 1;
        return SizedBox(
          height: math.min(maxHeight, rows * (height + gap) - gap),
          child: GridView.builder(
            primary: false,
            padding: EdgeInsets.zero,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              mainAxisExtent: height,
            ),
            itemCount: files.length + 1,
            itemBuilder: (context, index) => index < files.length
                ? _tile(index, side)
                : OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.all(4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: widget.onAdd,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.add, size: 32),
                        Text(add, textAlign: TextAlign.center),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _tile(int index, double width, {bool large = false}) {
    final file = widget.files[index];
    final type = fileCategory(file);
    final colors = Theme.of(context).colorScheme;
    final l10n = L10n.of(context);
    return Material(
      key: ObjectKey(file),
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (type == 'image')
            FutureBuilder<Uint8List>(
              future: _bytes.putIfAbsent(file, file.readAsBytes),
              builder: (context, snapshot) {
                const broken = Icon(Icons.broken_image_outlined);
                if (snapshot.hasError) return broken;
                if (!snapshot.hasData) return const SizedBox.shrink();
                return Image.memory(
                  snapshot.requireData,
                  cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                      .ceil(),
                  fit: large ? BoxFit.contain : BoxFit.cover,
                  errorBuilder: (_, _, _) => broken,
                );
              },
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 28, 6, 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    switch (type) {
                      'video' => Icons.video_file_outlined,
                      'audio' => Icons.audio_file_outlined,
                      _ => Icons.description_outlined,
                    },
                    size: 30,
                    color: colors.primary,
                  ),
                  const SizedBox(height: 4),
                  Flexible(
                    child: Text(
                      file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Flexible(
                    child: FutureBuilder<int>(
                      future: _sizes.putIfAbsent(file, file.length),
                      builder: (context, snapshot) => Text(
                        snapshot.data?.sizeString ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton.filledTonal(
              iconSize: 18,
              tooltip: l10n.remove,
              onPressed: widget.onRemove == null
                  ? null
                  : () => widget.onRemove!(index),
              icon: const Icon(Icons.close),
            ),
          ),
          if (type == 'image')
            Positioned(
              bottom: 0,
              right: 0,
              child: IconButton.filledTonal(
                iconSize: 18,
                tooltip: l10n.edit,
                onPressed: widget.onEdit == null
                    ? null
                    : () => widget.onEdit!(index),
                icon: const Icon(Icons.edit_outlined),
              ),
            ),
        ],
      ),
    );
  }
}
