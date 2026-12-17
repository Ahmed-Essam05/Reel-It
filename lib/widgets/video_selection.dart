import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/collections_store.dart';
import '../services/media.dart';
import 'save_collection_sheet.dart';
import 'video_info_sheet.dart';

class BatchActions {
  const BatchActions({required this.share, required this.delete});
  final Future<bool> Function(Set<String>) share;
  final Future<Set<String>> Function(Set<String>) delete;
}

mixin VideoSelection<T extends StatefulWidget> on State<T> {
  final _selected = <String>{};
  LocalHistoryEntry? _entry;
  bool _busy = false;
  bool get selecting => _entry != null;
  bool? selected(String id) => selecting ? _selected.contains(id) : null;

  void startSelection(String id) {
    if (selecting) return toggleSelection(id);
    FocusScope.of(context).unfocus();
    _selected.add(id);
    final entry = LocalHistoryEntry(
      onRemove: () {
        if (!mounted) return;
        setState(() {
          _entry = null;
          _selected.clear();
        });
      },
    );
    ModalRoute.of(context)!.addLocalHistoryEntry(entry);
    setState(() => _entry = entry);
  }

  void toggleSelection(String id) {
    if (_busy) return;
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
    if (_selected.isEmpty) _entry?.remove();
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _run(Future<bool> Function(Set<String>) action) async {
    if (_busy || _selected.isEmpty) return;
    final entry = _entry;
    setState(() => _busy = true);
    try {
      final done = await action(Set.unmodifiable(_selected));
      if (done && mounted && _entry == entry) entry?.remove();
    } catch (error) {
      _message('Could not complete the selection. Check access and try again.');
      debugPrint('Selection failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget selectionBar(
    List<AssetEntity> videos,
    CollectionsStore? store,
    BatchActions? actions, {
    Future<bool> Function(AssetEntity, String)? onRename,
    Future<void> Function(Set<String>)? onRemove,
    bool liked = false,
  }) {
    _selected.retainAll(videos.map((v) => v.mediaKey));
    final count = _selected.length;
    if (count == 0) {
      // A rename can take the last selection out of the current search.
      final entry = _entry;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _entry == entry && _selected.isEmpty) entry?.remove();
      });
    }
    final enabled = count > 0 && !_busy;
    final all = count == videos.length;
    final removeLabel = liked ? 'Unlike selected' : 'Remove from collection';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Close selection',
              onPressed: _busy ? null : () => _entry?.remove(),
              icon: const Icon(Icons.close),
            ),
            Expanded(
              child: Text(
                '$count selected',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (count == 1)
              IconButton(
                tooltip: 'Info',
                icon: const Icon(Icons.info_outline),
                onPressed: _busy
                    ? null
                    : () => showVideoInfoSheet(
                        context,
                        videos.firstWhere(
                          (v) => v.mediaKey == _selected.single,
                        ),
                        onRenameVideo: onRename,
                      ),
              ),
            IconButton(
              tooltip: all ? 'Clear selection' : 'Select all',
              onPressed: _busy
                  ? null
                  : () {
                      if (all) {
                        _entry?.remove();
                      } else {
                        setState(
                          () => _selected.addAll(videos.map((v) => v.mediaKey)),
                        );
                      }
                    },
              icon: Icon(all ? Icons.deselect : Icons.select_all),
            ),
          ],
        ),
        SizedBox(
          height: 48,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (_busy)
                const Icon(Icons.hourglass_top, semanticLabel: 'Waiting')
              else ...[
                if (onRemove != null)
                  _SelectionAction(
                    tooltip: removeLabel,
                    label: liked ? 'Unlike' : 'Remove',
                    icon: Icon(
                      liked
                          ? Icons.heart_broken_outlined
                          : Icons.bookmark_remove_outlined,
                    ),
                    onPressed: !enabled
                        ? null
                        : () => _run((ids) async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text('$removeLabel?'),
                                content: Text(
                                  'The ${ids.length == 1 ? 'selected item stays' : '${ids.length} selected items stay'} on your phone and in other collections.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: const Text('Cancel'),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: Text(liked ? 'Unlike' : 'Remove'),
                                  ),
                                ],
                              ),
                            );
                            if (ok != true || !mounted) return false;
                            await onRemove(ids);
                            return true;
                          }),
                  ),
                if (store != null)
                  _SelectionAction(
                    tooltip: 'Add to collection',
                    label: 'Add',
                    icon: const Icon(Icons.bookmark_add_outlined),
                    onPressed: !enabled
                        ? null
                        : () => _run((ids) async {
                            final name = await addSelectionToCollection(
                              context,
                              store,
                              ids,
                            );
                            if (name != null) _message('Saved to "$name".');
                            return name != null;
                          }),
                  ),
                if (actions != null) ...[
                  _SelectionAction(
                    tooltip: 'Share selected',
                    label: 'Share',
                    icon: const Icon(Icons.share_outlined),
                    onPressed: !enabled
                        ? null
                        : () => _run((ids) async {
                            final ok = await actions.share(ids);
                            if (!ok) {
                              _message('Could not share this selection.');
                            }
                            return ok;
                          }),
                  ),
                  _SelectionAction(
                    tooltip: 'Delete from device',
                    label: 'Delete',
                    color: Theme.of(context).colorScheme.error,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: !enabled
                        ? null
                        : () => _run((ids) async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text(
                                  'Delete ${(videos.any((a) => a.isPhoto) ? MediaMode.all : MediaMode.videos).count(ids.length)}?',
                                ),
                                content: const Text(
                                  'Permanently delete the selected items from this device and remove them from all collections? This cannot be undone.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: const Text('Cancel'),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: const Text('Delete'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed != true || !mounted) return false;
                            final removed = await actions.delete(ids);
                            _message(
                              'Deleted ${removed.length} of ${ids.length}.',
                            );
                            return removed.length == ids.length;
                          }),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SelectionAction extends StatelessWidget {
  const _SelectionAction({
    required this.tooltip,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.color,
  });

  final String tooltip;
  final String label;
  final Icon icon;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Tooltip(
        message: tooltip,
        child: TextButton(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            foregroundColor: color ?? Colors.white,
          ),
          onPressed: onPressed,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                Text(label, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
