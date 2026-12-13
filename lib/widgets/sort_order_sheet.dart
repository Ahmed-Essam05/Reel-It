import 'package:material_ui/material_ui.dart';

import '../services/sort_store.dart';

/// Shows a modal bottom sheet allowing the user to pick a [VideoSortOrder].
Future<VideoSortOrder?> showSortOrderSheet(
  BuildContext context,
  VideoSortOrder activeOrder, {
  bool includeHistory = false,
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
                  'Sort Feed By',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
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
                      order.label,
                      style: TextStyle(
                        color: order == activeOrder
                            ? const Color(0xFFFF2C55)
                            : Colors.white,
                        fontWeight: order == activeOrder
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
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
                    onTap: () => Navigator.of(sheetContext).pop(order),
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
    case VideoSortOrder.name:
      return Icons.sort_by_alpha_rounded;
    case VideoSortOrder.size:
      return Icons.storage_rounded;
    case VideoSortOrder.random:
      return Icons.shuffle_rounded;
  }
}
