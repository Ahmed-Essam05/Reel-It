import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/collections_store.dart';
import '../services/media.dart';

/// Opens a bottom sheet to save [asset] into an existing collection or create
/// a new one. Excludes the built-in "Liked" album.
Future<void> showSaveToCollectionSheet(
  BuildContext context,
  CollectionsStore collectionsStore,
  AssetEntity asset,
) {
  final messenger = ScaffoldMessenger.maybeOf(context);

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.grey.shade900,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      return ListenableBuilder(
        listenable: collectionsStore,
        builder: (builderContext, _) {
          final names = collectionsStore.collectionNames;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      'Save to Collection',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFFF2C55),
                      child: Icon(Icons.add_rounded, color: Colors.white),
                    ),
                    title: const Text(
                      'New Collection',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Create a new album and save this item there',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    onTap: () async {
                      final created = await showDialog<String>(
                        context: sheetContext,
                        builder: (_) => _NewCollectionDialog(
                          collectionsStore: collectionsStore,
                          videoIds: [asset.mediaKey],
                        ),
                      );
                      if (created != null && sheetContext.mounted) {
                        Navigator.of(sheetContext).pop();
                        messenger?.showSnackBar(
                          SnackBar(content: Text('Saved to "$created".')),
                        );
                      }
                    },
                  ),
                  if (names.isNotEmpty) ...[
                    const Divider(color: Colors.white12, height: 20),
                    for (final name in names)
                      Builder(
                        builder: (tileContext) {
                          final isSaved = collectionsStore.isVideoInCollection(
                            name,
                            asset.mediaKey,
                          );
                          final count = collectionsStore.visibleCount(name);
                          return ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            leading: Icon(
                              isSaved
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              color: isSaved
                                  ? const Color(0xFFFF2C55)
                                  : Colors.white70,
                            ),
                            title: Text(
                              CollectionsStore.reserved(name)
                                  ? "$name (collection)"
                                  : name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            subtitle: Text(
                              MediaMode.all.count(count),
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Icon(
                              isSaved
                                  ? Icons.check_circle_rounded
                                  : Icons.add_circle_outline_rounded,
                              color: isSaved
                                  ? const Color(0xFFFF2C55)
                                  : Colors.white54,
                            ),
                            onTap: () => collectionsStore
                                .toggleVideoInCollection(name, asset.mediaKey),
                          );
                        },
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<String?> addSelectionToCollection(
  BuildContext context,
  CollectionsStore store,
  Set<String> ids,
) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(title: Text('Add ${ids.length} to collection')),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('New Collection'),
            onTap: () async {
              final name = await showDialog<String>(
                context: context,
                builder: (_) => _NewCollectionDialog(
                  collectionsStore: store,
                  videoIds: ids,
                ),
              );
              if (name != null && context.mounted) Navigator.pop(context, name);
            },
          ),
          for (final name in store.collectionNames)
            ListTile(
              leading: const Icon(Icons.bookmark_outline),
              title: Text(
                CollectionsStore.reserved(name) ? "$name (collection)" : name,
              ),
              onTap: () async {
                await store.addVideosToCollection(name, ids);
                if (context.mounted) Navigator.pop(context, name);
              },
            ),
        ],
      ),
    ),
  );
}

class _NewCollectionDialog extends StatefulWidget {
  const _NewCollectionDialog({
    required this.collectionsStore,
    required this.videoIds,
  });

  final CollectionsStore collectionsStore;
  final Iterable<String> videoIds;

  @override
  State<_NewCollectionDialog> createState() => _NewCollectionDialogState();
}

class _NewCollectionDialogState extends State<_NewCollectionDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _errorText;
  bool _submitting = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _controller.text.trim();
    if (!CollectionsStore.isValidCollectionName(name)) {
      setState(() {
        _errorText = CollectionsStore.reserved(name)
            ? 'This name is reserved for likes'
            : 'Enter a collection name';
      });
      return;
    }

    setState(() => _submitting = true);
    final normalized = await widget.collectionsStore.createCollection(name);
    if (normalized != null) {
      await widget.collectionsStore.addVideosToCollection(
        normalized,
        widget.videoIds,
      );
    }
    if (mounted) {
      Navigator.of(context).pop(normalized);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.grey.shade900,
      title: const Text(
        'New Collection',
        style: TextStyle(color: Colors.white),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: 'Collection name',
          hintStyle: const TextStyle(color: Colors.white38),
          errorText: _errorText,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _submit,
          style: TextButton.styleFrom(foregroundColor: const Color(0xFFFF2C55)),
          child: const Text('Create & Save'),
        ),
      ],
    );
  }
}
