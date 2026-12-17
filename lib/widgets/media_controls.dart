import 'package:material_ui/material_ui.dart';

import '../services/media.dart';

Future<void> showPhotoSources(BuildContext context, MediaView view) async {
  final selected = {...view.sources};

  final applied = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('Photo sources'),
              trailing: TextButton(
                onPressed: () =>
                    update(() => selected.addAll(PhotoSource.values)),
                child: const Text('Reset'),
              ),
            ),
            for (final source in PhotoSource.values)
              CheckboxListTile(
                title: Text(source.label),
                value: selected.contains(source),
                onChanged: (v) => update(() {
                  if (v == true) {
                    selected.add(source);
                  } else {
                    selected.remove(source);
                  }
                }),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Apply'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  if (context.mounted && applied == true) view.filter(selected);
}

class MediaControls extends StatelessWidget {
  const MediaControls({
    super.key,
    required this.mode,
    required this.select,
    this.onSheet,
  });
  final MediaMode mode;
  final ValueChanged<MediaMode> select;
  final ValueChanged<bool>? onSheet;
  @override
  Widget build(BuildContext context) => PopupMenuButton<MediaMode>(
    tooltip: 'Media type',
    initialValue: mode,
    position: PopupMenuPosition.under,
    color: const Color(0xff242428),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    onOpened: () => onSheet?.call(true),
    onCanceled: () => onSheet?.call(false),
    onSelected: (value) {
      onSheet?.call(false);
      select(value);
    },
    itemBuilder: (_) => [
      for (final value in MediaMode.values)
        PopupMenuItem(
          value: value,
          child: Row(
            children: [
              Expanded(child: Text(value.label)),
              if (mode == value)
                const Icon(Icons.check, color: Color(0xffff607d)),
            ],
          ),
        ),
    ],
    child: Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xe61c1c20),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            mode.label,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.keyboard_arrow_down, size: 20),
        ],
      ),
    ),
  );
}

class FilterButton extends StatelessWidget {
  const FilterButton({super.key, required this.onPressed, this.active = false});
  final VoidCallback onPressed;
  final bool active;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Filter & Sort',
    onPressed: onPressed,
    icon: Icon(
      Icons.tune_rounded,
      color: active ? const Color(0xffff607d) : Colors.white,
    ),
  );
}
