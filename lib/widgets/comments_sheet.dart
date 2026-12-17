import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../services/comments_store.dart';

const _ink = Color(0xff19191e);
const _muted = Color(0xff666670);
const _pink = Color(0xffdf1648);
const _blue = Color(0xff24569b);
const _paper = Color(0xfff3f3f5);

String _time(int ms) {
  final d = Duration(milliseconds: ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours > 0 ? "${d.inHours}:" : ""}${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

String _age(DateTime created) {
  final d = DateTime.now().difference(created);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} hr ago';
  if (d.inDays == 1) return '1 day ago';
  return '${d.inDays} days ago';
}

Future<void> showComments(
  BuildContext context,
  CommentsStore store,
  String mediaKey,
  ValueNotifier<VideoPlayerController?> player, {
  Widget? photoPreview,
}) => showGeneralDialog<void>(
  context: context,
  barrierLabel: 'Comments',
  transitionDuration: const Duration(milliseconds: 220),
  pageBuilder: (_, animation, _) => Theme(
    data: ThemeData.light().copyWith(
      scaffoldBackgroundColor: Colors.black,
      colorScheme: ColorScheme.fromSeed(seedColor: _pink)
          .copyWith(primary: _pink, surface: Colors.white),
    ),
    child: CommentsSheet(
      store: store,
      mediaKey: mediaKey,
      player: player,
      photoPreview: photoPreview,
    ),
  ),
);

class CommentsSheet extends StatefulWidget {
  const CommentsSheet({
    super.key,
    required this.store,
    required this.mediaKey,
    this.photoPreview,
    required this.player,
  });
  final CommentsStore store;
  final String mediaKey;
  final Widget? photoPreview;
  final ValueNotifier<VideoPlayerController?> player;
  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final _sheet = DraggableScrollableController();
  // Listen to drag notifications only. A keyboard resize can replace the
  // sheet controller's extent during layout, while siblings are building.
  final _dragExtent = ValueNotifier<double?>(null);
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _keys = <int, GlobalKey>{};
  List<MediaComment>? _notes;
  int? _edit, _position;
  bool _busy = false;
  VoidCallback? _retry;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _dragExtent.dispose();
    _sheet.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load({int? reveal}) async {
    try {
      final rows = await widget.store.thread(widget.mediaKey);
      if (!mounted) return;
      setState(() {
        _notes = rows;
        _retry = null;
      });
      if (reveal != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final target = _keys[reveal]?.currentContext;
          if (mounted && target != null) {
            Scrollable.ensureVisible(
              target,
              duration: const Duration(milliseconds: 180),
            );
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _retry = () => _load(reveal: reveal));
    }
  }

  void _clear() {
    _text.clear();
    _edit = null;
    _position = null;
    _retry = null;
    _focus.unfocus();
  }

  Future<void> _write(
    Future<int?> Function() operation, {
    bool clear = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _retry = null;
    });
    try {
      final id = await operation();
      if (!mounted) return;
      if (clear) setState(_clear);
      await _load(reveal: id);
    } catch (_) {
      if (mounted) {
        setState(() => _retry = () => _write(operation, clear: clear));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _send() {
    if (_text.text.trim().isEmpty || _busy) return;
    _write(
      () => widget.store.save(
        widget.mediaKey,
        _text.text,
        id: _edit,
        position: _position,
      ),
      clear: true,
    );
  }

  void _seek(int ms) {
    final player = widget.player.value;
    if (player == null) return;
    _focus.unfocus();
    player.seekTo(Duration(milliseconds: ms));
  }

  Future<void> _menu(MediaComment note) async {
    if (_busy) return;
    _focus.unfocus();
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final entry in <String, IconData>{
              'Edit': Icons.edit_outlined,
              'Copy text': Icons.copy_rounded,
              note.pinned ? 'Unpin' : 'Pin': Icons.push_pin_outlined,
              if (note.position != null) 'Jump to timestamp': Icons.schedule,
              'Delete': Icons.delete_outline,
            }.entries)
              ListTile(
                leading: Icon(entry.value),
                title: Text(entry.key),
                textColor: entry.key == 'Delete' ? _pink : _ink,
                onTap: () => Navigator.pop(ctx, entry.key),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'Edit':
        setState(() {
          _edit = note.id;
          _position = note.position;
          _retry = null;
          _text.text = note.body;
          _text.selection = TextSelection.collapsed(offset: note.body.length);
        });
        _focus.requestFocus();
      case 'Copy text':
        await Clipboard.setData(ClipboardData(text: note.body));
      case 'Jump to timestamp':
        _seek(note.position!);
      case 'Pin':
      case 'Unpin':
        _write(() async {
          await widget.store.pin(widget.mediaKey, note.id, !note.pinned);
          return note.id;
        });
      case 'Delete':
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Delete comment?'),
            content: const Text('This comment will be permanently removed.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (yes == true && mounted) {
          _write(() async {
            await widget.store.delete(widget.mediaKey, note.id);
            return null;
          }, clear: _edit == note.id);
        }
    }
  }

  Widget _avatar() => const ExcludeSemantics(
    child: CircleAvatar(
      radius: 17,
      backgroundColor: Color(0xffe9e9ee),
      child: Icon(Icons.person_rounded, size: 25, color: Color(0xff898994)),
    ),
  );

  Widget _row(MediaComment note) => Semantics(
    key: _keys.putIfAbsent(note.id, () => GlobalKey()),
    customSemanticsActions: {
      const CustomSemanticsAction(label: 'Comment actions'): () => _menu(note),
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => _menu(note),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _avatar(),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      const Text(
                        'You',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (note.pinned)
                        const Text(
                          'Pinned',
                          style: TextStyle(
                            color: _pink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (note.position != null)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: _blue,
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(48, 32),
                          ),
                          onPressed: () => _seek(note.position!),
                          icon: const Icon(Icons.play_circle_outline, size: 17),
                          label: Text(_time(note.position!)),
                        ),
                      Text(
                        note.body,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          color: _ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${_age(note.created)}${note.edited ? " · Edited" : ""}',
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _composer(bool compact) => Material(
    color: Colors.white,
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(height: 1, color: Color(0xffe7e7ea)),
          if (_retry != null)
            TextButton(
              onPressed: _retry,
              child: const Text('Comments unavailable · Retry'),
            ),
          if (_edit != null || _position != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_position != null)
                      InputChip(
                        label: Text(
                          _time(_position!),
                          style: const TextStyle(color: _blue),
                        ),
                        deleteButtonTooltipMessage: 'Remove timestamp',
                        onDeleted: _busy
                            ? null
                            : () => setState(() => _position = null),
                      ),
                    if (_edit != null && _position == null)
                      const SizedBox.shrink(),
                    if (_edit != null)
                      TextButton(
                        onPressed: _busy ? null : () => setState(_clear),
                        child: const Text('Cancel'),
                      ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                if (!compact) ...[_avatar(), const SizedBox(width: 10)],
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: _paper,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _text,
                            focusNode: _focus,
                            readOnly: _busy,
                            keyboardType: TextInputType.multiline,
                            minLines: 1,
                            maxLines: compact ? 1 : 4,
                            style: const TextStyle(fontSize: 15, color: _ink),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              hintText: 'Add a comment…',
                              hintStyle: TextStyle(color: _muted),
                              contentPadding: EdgeInsets.only(
                                left: 15,
                                right: 2,
                              ),
                            ),
                          ),
                        ),
                        if (widget.photoPreview == null)
                          ValueListenableBuilder(
                            valueListenable: widget.player,
                            builder: (_, player, _) => IconButton(
                              tooltip: 'Attach timestamp',
                              icon: const Icon(
                                Icons.schedule_rounded,
                                size: 22,
                              ),
                              onPressed: player == null || _busy
                                  ? null
                                  : () => setState(
                                      () => _position =
                                          player.value.position.inMilliseconds,
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                ValueListenableBuilder(
                  valueListenable: _text,
                  builder: (_, value, _) {
                    final enabled = value.text.trim().isNotEmpty && !_busy;
                    return IconButton(
                      tooltip: _edit == null ? 'Send' : 'Save changes',
                      onPressed: enabled ? _send : null,
                      icon: CircleAvatar(
                        radius: 17,
                        backgroundColor: enabled
                            ? _pink
                            : const Color(0xffdedee4),
                        child: Icon(
                          _edit == null
                              ? Icons.arrow_upward_rounded
                              : Icons.check_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final count = widget.store.count(widget.mediaKey);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final h = box.maxHeight;
            final compact =
                h < 450 || MediaQuery.textScalerOf(context).scale(15) > 19;
            final start = keyboard || compact ? .88 : .65;
            final minimum = (64 / h).clamp(.32, .60);
            return Stack(
              children: [
                ValueListenableBuilder(
                  valueListenable: _dragExtent,
                  builder: (_, dragged, child) {
                    final extent = dragged ?? start;
                    return SizedBox(
                      width: double.infinity,
                      height: h * (1 - extent),
                      child: Center(child: child),
                    );
                  },
                  child:
                      widget.photoPreview ??
                      ValueListenableBuilder(
                        valueListenable: widget.player,
                        builder: (_, player, _) => player == null
                            ? const SizedBox.shrink()
                            : AspectRatio(
                                aspectRatio: player.value.aspectRatio,
                                child: VideoPlayer(player),
                              ),
                      ),
                ),
                NotificationListener<DraggableScrollableNotification>(
                  onNotification: (n) {
                    _dragExtent.value = n.extent;
                    if (n.extent <= n.minExtent &&
                        ModalRoute.of(context)?.isCurrent == true) {
                      Navigator.pop(context);
                    }
                    return false;
                  },
                  child: DraggableScrollableSheet(
                    controller: _sheet,
                    initialChildSize: start,
                    minChildSize: minimum,
                    maxChildSize: .95,
                    snap: true,
                    snapSizes: [start],
                    builder: (ctx, scroll) => SlideTransition(
                      position:
                          Tween(begin: const Offset(0, .16), end: Offset.zero)
                              .chain(CurveTween(curve: Curves.easeOutCubic))
                              .animate(ModalRoute.of(ctx)!.animation!),
                      child: Material(
                        color: Colors.white,
                        clipBehavior: Clip.antiAlias,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(20),
                        ),
                        child: LayoutBuilder(
                          builder: (_, bounds) => Column(
                            children: [
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onVerticalDragUpdate: (d) => _sheet.jumpTo(
                                  (_sheet.size - d.delta.dy / h).clamp(
                                    minimum,
                                    .95,
                                  ),
                                ),
                                onVerticalDragEnd: (d) {
                                  if (_sheet.size < start - .12 ||
                                      (d.primaryVelocity ?? 0) > 650) {
                                    if (ModalRoute.of(ctx)?.isCurrent == true) {
                                      Navigator.pop(ctx);
                                    }
                                    return;
                                  }
                                  _sheet.animateTo(
                                    _sheet.size > start + .06 ? .95 : start,
                                    duration: const Duration(milliseconds: 180),
                                    curve: Curves.easeOut,
                                  );
                                },
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    const SizedBox(
                                      height: 56,
                                      width: double.infinity,
                                    ),
                                    Align(
                                      alignment: Alignment.topCenter,
                                      child: Transform.translate(
                                        offset: const Offset(0, -19),
                                        child: Container(
                                          width: 34,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: const Color(0xffd7d7dc),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        50,
                                        9,
                                        50,
                                        0,
                                      ),
                                      child: Text(
                                        '$count ${count == 1 ? "comment" : "comments"}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: _ink,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: IconButton(
                                        tooltip: 'Close comments',
                                        onPressed: () => Navigator.pop(ctx),
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          color: _ink,
                                          size: 22,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: SingleChildScrollView(
                                  controller: scroll,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  child: Column(
                                    children: [
                                      if (_notes == null && _retry == null)
                                        const LinearProgressIndicator(),
                                      if (_notes?.isEmpty == true)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 36,
                                            horizontal: 20,
                                          ),
                                          child: Column(
                                            children: [
                                              const Icon(
                                                Icons
                                                    .chat_bubble_outline_rounded,
                                                size: 34,
                                                color: _muted,
                                              ),
                                              const SizedBox(height: 12),
                                              const Text(
                                                'No comments yet',
                                                style: TextStyle(
                                                  fontSize: 17,
                                                  fontWeight: FontWeight.w600,
                                                  color: _ink,
                                                ),
                                              ),
                                              const SizedBox(height: 5),
                                              Text(
                                                widget.photoPreview == null
                                                    ? 'Leave a private note on this video.'
                                                    : 'Leave a private note on this photo.',
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  color: _muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      for (final note
                                          in _notes ?? <MediaComment>[])
                                        _row(note),
                                    ],
                                  ),
                                ),
                              ),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: math.max(0, bounds.maxHeight - 56),
                                ),
                                child: SingleChildScrollView(
                                  reverse: true,
                                  child: _composer(compact),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
