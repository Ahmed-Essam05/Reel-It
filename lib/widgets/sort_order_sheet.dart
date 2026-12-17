import 'package:material_ui/material_ui.dart';

import '../services/sort_store.dart';

/// Shows a modal bottom sheet allowing the user to pick a [VideoSortOrder].
Future<VideoSortOrder?> showSortOrderSheet(
  BuildContext context,
  VideoSortOrder activeOrder, {
  bool includeHistory = false,
  VoidCallback? date,
  String? dateLabel,
  VoidCallback? sources,
}) {
  return showModalBottomSheet<VideoSortOrder>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.grey.shade900,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  'Filter & Sort',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (date != null)
                ListTile(
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: const Text('Filter by date'),
                  subtitle: Text(dateLabel ?? 'Any Date'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    date();
                  },
                ),
              if (sources != null)
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Photo sources'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    sources();
                  },
                ),
              if (date != null || sources != null) const Divider(),
              for (final order in VideoSortOrder.values)
                if (includeHistory || order != VideoSortOrder.history)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Icon(
                      _iconForSortOrder(order),
                      color: order == activeOrder
                          ? const Color(0xFFFF2C55)
                          : Colors.white70,
                    ),
                    title: Text(
                      order == VideoSortOrder.random && order == activeOrder
                          ? 'Shuffle again'
                          : order.label,
                      style: TextStyle(
                        color: order == activeOrder
                            ? const Color(0xFFFF2C55)
                            : Colors.white,
                        fontWeight: order == activeOrder
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    subtitle: order.description.isEmpty
                        ? null
                        : Text(
                            order.description,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                    trailing: order == activeOrder
                        ? const Icon(
                            Icons.check_rounded,
                            color: Color(0xFFFF2C55),
                          )
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop(
                      order != activeOrder || order == VideoSortOrder.random
                          ? order
                          : null,
                    ),
                  ),
            ],
          ),
        ),
      );
    },
  );
}

IconData _iconForSortOrder(VideoSortOrder order) {
  switch (order) {
    case VideoSortOrder.history:
      return Icons.history;
    case VideoSortOrder.date:
      return Icons.calendar_today_rounded;
    case VideoSortOrder.oldest:
      return Icons.calendar_month_outlined;
    case VideoSortOrder.name:
      return Icons.sort_by_alpha_rounded;
    case VideoSortOrder.size:
      return Icons.storage_rounded;
    case VideoSortOrder.random:
      return Icons.shuffle_rounded;
  }
}
