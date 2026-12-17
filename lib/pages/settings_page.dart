import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/media.dart';
import '../services/playback_store.dart';

const _descriptionStyle = TextStyle(
  color: Colors.white54,
  fontSize: 13,
  height: 1.4,
  fontWeight: FontWeight.w400,
);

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

Future<int?> chooseSeekDuration(
  BuildContext context,
  int current, {
  bool slideshow = false,
}) async {
  final choice = await showModalBottomSheet<int>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(slideshow ? 'Slideshow duration' : 'Seek duration'),
          ),
          for (final seconds in [5, 10, 0])
            ListTile(
              title: Text(
                seconds == 0 ? 'Custom duration' : '$seconds seconds',
              ),
              trailing:
                  (seconds == 0
                      ? ![5, 10].contains(current)
                      : current == seconds)
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(context, seconds),
            ),
        ],
      ),
    ),
  );
  if (choice != 0 || !context.mounted) return choice;
  final form = GlobalKey<FormState>();
  var value = current;
  return showDialog<int>(
    context: context,
    builder: (context) {
      void save() {
        if (form.currentState!.validate()) Navigator.of(context).pop(value);
      }

      return AlertDialog(
        title: const Text('Custom duration'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: '$current',
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Seconds'),
            validator: (text) {
              value = int.tryParse(text ?? '', radix: 10) ?? 0;
              return value > 0 ? null : 'Enter a positive whole number';
            },
            onFieldSubmitted: (_) => save(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(onPressed: save, child: const Text('Save')),
        ],
      );
    },
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.store,
    required this.catalog,
    this.photos,
    this.togglePhotos,
    this.reselect,
  });
  final PhotoSettings? photos;
  final ValueChanged<bool>? togglePhotos;
  final VoidCallback? reselect;

  final PlaybackStore store;
  final ValueListenable<List<AssetEntity>> catalog;

  @override
  Widget build(BuildContext context) {
    Widget category(
      String title,
      IconData icon,
      String hint,
      WidgetBuilder content,
    ) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      leading: Icon(icon, color: Colors.white),
      title: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(hint, style: _descriptionStyle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(title)),
            body: SafeArea(
              child: ListenableBuilder(
                listenable: Listenable.merge([store, photos]),
                builder: (context, _) =>
                    SingleChildScrollView(child: content(context)),
              ),
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          children: [
            category(
              'Playback',
              Icons.play_circle_outline,
              'Speed and continue watching',
              (context) => Column(
                children: [
                  ListTile(
                    title: const Text('Playback speed'),
                    trailing: _SettingValue(speedLabel(store.speed)),
                    onTap: () async {
                      final speed = await chooseSpeed(context, store.speed);
                      if (context.mounted && speed != null) {
                        await store.setSpeed(speed);
                      }
                    },
                  ),
                  SwitchListTile(
                    title: const Text('Continue watching'),
                    value: store.continueWatching,
                    onChanged: store.setContinueWatching,
                  ),
                ],
              ),
            ),
            category(
              'Gestures',
              Icons.touch_app_outlined,
              'Double-tap seeking and speed boost',
              (context) => Column(
                children: [
                  SwitchListTile(
                    title: const Text('Double-tap seeking'),
                    subtitle: Text(
                      store.edgeSeek
                          ? 'Double-tap the left edge to rewind, the right to skip ahead, or the center to like.'
                          : 'Double-tap anywhere on a video to like it.',
                      style: _descriptionStyle,
                    ),
                    value: store.edgeSeek,
                    onChanged: store.setEdgeSeek,
                  ),
                  ListTile(
                    title: const Text('Seek duration'),
                    trailing: _SettingValue('${store.seekSeconds} sec'),
                    enabled: store.edgeSeek,
                    onTap: () async {
                      final seconds = await chooseSeekDuration(
                        context,
                        store.seekSeconds,
                      );
                      if (context.mounted && seconds != null) {
                        await store.setSeekSeconds(seconds);
                      }
                    },
                  ),
                  SwitchListTile(
                    title: const Text('Adaptive speed boost'),
                    subtitle: const Text(
                      'Hold to play faster based on your current speed. Release to resume that speed.',
                      style: _descriptionStyle,
                    ),
                    value: store.adaptiveBoost,
                    onChanged: store.setAdaptiveBoost,
                  ),
                ],
              ),
            ),
            if (photos != null)
              category(
                'Photos',
                Icons.photo_outlined,
                'Include photos, background and slideshow',
                (_) => _MediaSettings(this),
              ),
            category(
              'Library & Privacy',
              Icons.folder_outlined,
              'Folder visibility and saved items',
              (context) {
                final photos = this.photos;
                return Column(
                  children: [
                    ListTile(
                      title: const Text('Hidden folders'),
                      trailing: _SettingValue('${store.hidden.length}'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              _FolderPicker(store: store, catalog: catalog),
                        ),
                      ),
                    ),
                    if (photos != null && photos.enabled)
                      ListTile(
                        title: const Text('Included photo folders'),
                        subtitle: const Text(
                          'Choose which folders show photos in the app. Videos are unaffected.',
                          style: _descriptionStyle,
                        ),
                        trailing: _SettingValue(
                          photos.folders?.length.toString() ?? 'All',
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => _PhotoFolders(photos, catalog),
                          ),
                        ),
                      ),
                    _FilterSavedSwitch(store),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingValue extends StatelessWidget {
  const _SettingValue(this.value);
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(value),
      const SizedBox(width: 8),
      const Icon(Icons.chevron_right),
    ],
  );
}

class _FilterSavedSwitch extends StatelessWidget {
  const _FilterSavedSwitch(this.store);
  final PlaybackStore store;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: const Text('Apply to likes and collections'),
    subtitle: const Text(
      'Also hide items from hidden folders in likes and collections. They stay saved.',
      style: _descriptionStyle,
    ),
    value: store.filterSaved,
    onChanged: store.setFilterSaved,
  );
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
                return Column(
                  children: [
                    ListenableBuilder(
                      listenable: widget.store,
                      builder: (_, _) => _FilterSavedSwitch(widget.store),
                    ),
                    const Divider(),
                    const ListTile(title: Text('Choose folders to hide')),
                  ],
                );
              }
              final path = paths[i - 1];
              final count = counts[path];
              return CheckboxListTile(
                title: Text(path.isEmpty ? 'Unknown folder' : path),
                subtitle: Text(MediaMode.all.count(count!)),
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

class _MediaSettings extends StatelessWidget {
  const _MediaSettings(this.page);
  final SettingsPage page;
  @override
  Widget build(BuildContext context) {
    final photos = page.photos!;
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) => Column(
        children: [
          SwitchListTile(
            title: const Text('Include photos'),
            value: photos.enabled,
            onChanged: photos.busy && !photos.enabled
                ? null
                : page.togglePhotos,
            subtitle: photos.limited
                ? const Text(
                    'Limited access · Only selected photos are available',
                    style: _descriptionStyle,
                  )
                : null,
          ),
          if (photos.error != null)
            ListTile(
              title: Text(photos.error!),
              subtitle: Wrap(
                children: [
                  TextButton(
                    onPressed: () => page.togglePhotos!(true),
                    child: const Text('Retry'),
                  ),
                  TextButton(
                    onPressed: PhotoManager.openSetting,
                    child: const Text('Open App Settings'),
                  ),
                ],
              ),
            ),
          if (photos.limited)
            ValueListenableBuilder(
              valueListenable: page.catalog,
              builder: (_, items, _) => ListTile(
                title: Text(
                  !photos.loading && !items.any((a) => a.isPhoto)
                      ? 'No photos selected'
                      : 'Change selected photos',
                ),
                trailing: const Icon(Icons.photo_library_outlined),
                onTap: photos.busy ? null : page.reselect,
              ),
            ),
          if (photos.enabled) ...[
            ListTile(
              title: const Text('Photo background'),
              trailing: _SettingValue(photos.blurred ? 'Blurred' : 'Black'),
              onTap: () => photos.blur(!photos.blurred),
            ),
            SwitchListTile(
              title: const Text('Auto slideshow'),
              subtitle: const Text(
                'Advance in photo-only viewers',
                style: _descriptionStyle,
              ),
              value: photos.slideshow,
              onChanged: photos.play,
            ),
            ListTile(
              title: const Text('Slideshow duration'),
              trailing: _SettingValue('${photos.seconds} sec'),
              onTap: () async {
                final value = await chooseSeekDuration(
                  context,
                  photos.seconds,
                  slideshow: true,
                );
                if (value != null && context.mounted) photos.interval(value);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _PhotoFolders extends StatefulWidget {
  const _PhotoFolders(this.settings, this.catalog);
  final PhotoSettings settings;
  final ValueListenable<List<AssetEntity>> catalog;
  @override
  State<_PhotoFolders> createState() => _PhotoFoldersState();
}

class _PhotoFoldersState extends State<_PhotoFolders> {
  late Set<String>? selected = widget.settings.folders?.toSet();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Photo folders'),
      actions: [
        TextButton(
          onPressed: () {
            widget.settings.setFolders(selected);
            Navigator.pop(context);
          },
          child: const Text('Apply'),
        ),
      ],
    ),
    body: ValueListenableBuilder(
      valueListenable: widget.catalog,
      builder: (_, items, _) {
        final paths = {
          ...items.where((a) => a.isPhoto).map(folderOf),
          ...?selected,
        }.toList()..sort();
        return ListView.builder(
          itemCount: paths.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) {
              return CheckboxListTile(
                title: const Text('All folders, including new ones'),
                value: selected == null,
                onChanged: (v) =>
                    setState(() => selected = v == true ? null : <String>{}),
              );
            }
            final path = paths[i - 1];
            return CheckboxListTile(
              title: Text(path.isEmpty ? 'Unknown folder' : path),
              value: selected?.contains(path) ?? true,
              onChanged: (v) => setState(() {
                selected ??= paths.toSet();
                if (v == true) {
                  selected!.add(path);
                } else {
                  selected!.remove(path);
                }
              }),
            );
          },
        );
      },
    ),
  );
}
