import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/playback_store.dart';

Future<double?> chooseSpeed(BuildContext context, double current) {
  return showModalBottomSheet<double>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Playback speed')),
          for (final speed in PlaybackStore.speeds)
            ListTile(
              title: Text(speedLabel(speed)),
              trailing: speed == current
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(context, speed),
            ),
        ],
      ),
    ),
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.store, required this.catalog});
  final PlaybackStore store;
  final ValueListenable<List<AssetEntity>> catalog;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          return ListView(
            children: [
              ListTile(
                leading: const Icon(Icons.speed),
                title: const Text('Playback speed'),
                trailing: Text(speedLabel(store.speed)),
                onTap: () async {
                  final speed = await chooseSpeed(context, store.speed);
                  if (context.mounted && speed != null) {
                    await store.setSpeed(speed);
                  }
                },
              ),
              SwitchListTile(
                title: const Text('Continue watching'),
                subtitle: const Text('Resume videos from where you left off.'),
                value: store.continueWatching,
                onChanged: store.setContinueWatching,
              ),
              SwitchListTile(
                title: const Text('Double-tap to seek'),
                subtitle: const Text(
                  'Skip 10 seconds at either edge. Double-tap the middle to like.',
                ),
                value: store.edgeSeek,
                onChanged: store.setEdgeSeek,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: const Text('Hidden folders'),
                subtitle: Text(
                  '${store.hidden.length} hidden from the Feed tab',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        _FolderPicker(store: store, catalog: catalog),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.store, required this.catalog});
  final PlaybackStore store;
  final ValueListenable<List<AssetEntity>> catalog;
  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  late final _hidden = {...widget.store.hidden};
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hidden folders'),
        actions: [
          TextButton(
            onPressed: () async {
              await widget.store.setHidden(_hidden);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
      body: ValueListenableBuilder(
        valueListenable: widget.catalog,
        builder: (context, videos, _) {
          final counts = {for (final folder in widget.store.hidden) folder: 0};
          for (final video in videos) {
            final folder = folderOf(video);
            counts[folder] = (counts[folder] ?? 0) + 1;
          }
          final paths = counts.keys.toList()..sort();
          return ListView.builder(
            itemCount: paths.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Check folders to hide their videos from Feed. You can still open them from Home, Saved and watch history.',
                  ),
                );
              }
              final path = paths[i - 1];
              final count = counts[path];
              return CheckboxListTile(
                title: Text(path.isEmpty ? 'Unknown folder' : path),
                subtitle: Text('$count ${count == 1 ? "video" : "videos"}'),
                value: _hidden.contains(path),
                onChanged: (checked) => setState(() {
                  if (checked == true) {
                    _hidden.add(path);
                  } else {
                    _hidden.remove(path);
                  }
                }),
              );
            },
          );
        },
      ),
    );
  }
}
