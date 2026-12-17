import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/media.dart';
import '../services/thumbnail_cache.dart';

/// 3-column grid thumbnail tile for a local video.
class VideoGridTile extends StatefulWidget {
  const VideoGridTile({
    super.key,
    required this.asset,
    required this.onTap,
    this.onLongPress,
    this.selected,
    this.isLiked = false,
  });

  final AssetEntity asset;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool? selected;
  final bool isLiked;

  @override
  State<VideoGridTile> createState() => _VideoGridTileState();
}

class _VideoGridTileState extends State<VideoGridTile> {
  late Future<Uint8List?> _thumbFuture;

  @override
  void initState() {
    super.initState();
    _thumbFuture = ThumbnailCache.shared.load(widget.asset, 320);
  }

  @override
  void didUpdateWidget(covariant VideoGridTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.mediaKey != widget.asset.mediaKey ||
        oldWidget.asset.modifiedDateSecond != widget.asset.modifiedDateSecond) {
      _thumbFuture = ThumbnailCache.shared.load(widget.asset, 320);
    }
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (duration.inHours > 0) {
      return '${duration.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: Colors.grey.shade900),
          FutureBuilder<Uint8List?>(
            key: ValueKey(widget.asset.mediaKey),
            future: _thumbFuture,
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              if (bytes == null) {
                return const Center(
                  child: Icon(Icons.perm_media_outlined, color: Colors.white24),
                );
              }
              return Image.memory(bytes, fit: BoxFit.cover);
            },
          ),
          if (widget.selected != null)
            Container(
              decoration: BoxDecoration(
                color: widget.selected! ? Colors.black38 : null,
                border: widget.selected!
                    ? Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 3,
                      )
                    : null,
              ),
              alignment: Alignment.topLeft,
              padding: const EdgeInsets.all(6),
              child: Icon(
                widget.selected! ? Icons.check_circle : Icons.circle_outlined,
                color: widget.selected!
                    ? Theme.of(context).colorScheme.primary
                    : Colors.white,
                shadows: const [Shadow(blurRadius: 5)],
                semanticLabel: widget.selected! ? 'Selected' : 'Unselected',
              ),
            ),
          if (widget.isLiked)
            const Positioned(
              top: 6,
              right: 6,
              child: Icon(
                Icons.favorite,
                size: 16,
                color: Color(0xFFFF2C55),
                shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
              ),
            ),
          if (!widget.asset.isPhoto)
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  _formatDuration(widget.asset.videoDuration),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
