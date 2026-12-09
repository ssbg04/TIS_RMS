import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/notification_provider.dart';
import '../../../../domain/entities/notification_model.dart';
import '../../../../core/utils/date_utils.dart' as pht;

class NotificationDropdownWidget extends ConsumerStatefulWidget {
  final List<NotificationModel> notifications;
  final Function(BuildContext, String, String, String, IconData, Color)
  onViewActivity;
  final Function(String) getIcon;
  final Function(String) getColor;
  final bool showCardChrome;

  const NotificationDropdownWidget({
    super.key,
    required this.notifications,
    required this.onViewActivity,
    required this.getIcon,
    required this.getColor,
    this.showCardChrome = true,
  });

  @override
  ConsumerState<NotificationDropdownWidget> createState() =>
      _NotificationDropdownWidgetState();
}

class _NotificationDropdownWidgetState
    extends ConsumerState<NotificationDropdownWidget> {
  int _displayCount = 5;
  int? _hoveredId;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardSurface = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final hairlineColor =
        isDark ? const Color(0xFF38383A) : const Color(0xFFDCDCE0);
    final primaryLabel = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final secondaryLabel =
        isDark ? const Color(0xFF98989D) : const Color(0xFF6E6E73);
    final tertiaryLabel = const Color(0xFF8E8E93);
    final unreadDotColor =
        isDark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);
    final accentGreen =
        isDark ? const Color(0xFF34D399) : const Color(0xFF1C8248);

    final notificationsState = ref.watch(notificationsProvider);
    final list = notificationsState.value ?? widget.notifications;
    final displayList = list.take(_displayCount).toList();
    final hasMore = list.length > _displayCount;

    Widget wrapPopoverCard(Widget child) {
      if (!widget.showCardChrome) return child;
      return Container(
        width: 320,
        decoration: BoxDecoration(
          color: cardSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: hairlineColor, width: 0.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.06),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: child,
        ),
      );
    }

    if (list.isEmpty) {
      return wrapPopoverCard(
        SizedBox(
          width: 320,
          height: 132,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black).withValues(
                      alpha: 0.06,
                    ),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    Icons.notifications_off_rounded,
                    size: 19,
                    color: secondaryLabel,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'No new notifications',
                  style: TextStyle(
                    color: secondaryLabel,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return wrapPopoverCard(
      SizedBox(
        width: 320,
        height: math.min(
          400,
          (displayList.length * 82.0) + (hasMore ? 46.0 : 0.0) + 8.0,
        ),
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: displayList.length + (hasMore ? 1 : 0),
          separatorBuilder: (context, index) {
            final isBeforeLoadMore = hasMore && index == displayList.length - 1;
            return Padding(
              padding: EdgeInsets.only(
                left: isBeforeLoadMore ? 0 : 56,
                right: isBeforeLoadMore ? 0 : 14,
              ),
              child: Container(height: 0.5, color: hairlineColor),
            );
          },
          itemBuilder: (context, index) {
            if (index == displayList.length) {
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _displayCount += 5;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    alignment: Alignment.center,
                    child: Text(
                      'Load More',
                      style: TextStyle(
                        color: accentGreen,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                ),
              );
            }

            final note = displayList[index];
            final icon = widget.getIcon(note.title) as IconData;
            final color = widget.getColor(note.title) as Color;
            final isHovered = _hoveredId == note.id;

            final itemWidget = MouseRegion(
              onEnter: (_) => setState(() => _hoveredId = note.id),
              onExit: (_) => setState(() => _hoveredId = null),
              child: Material(
                color: isHovered
                    ? (isDark
                          ? Colors.white.withValues(alpha: 0.04)
                          : Colors.black.withValues(alpha: 0.025))
                    : Colors.transparent,
                child: InkWell(
                  onTap: () {
                    ref
                        .read(notificationsProvider.notifier)
                        .markAsRead(note.id);
                    Future.delayed(const Duration(milliseconds: 100), () {
                      if (context.mounted) {
                        widget.onViewActivity(
                          context,
                          note.title,
                          note.message,
                          pht.formatModalDate(note.createdAt),
                          icon,
                          color,
                        );
                      }
                    });
                  },
                  child: Container(
                    width: 320,
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 14,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          margin: const EdgeInsets.only(top: 1),
                          decoration: BoxDecoration(
                            color: color.withValues(
                              alpha: isDark ? 0.22 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(7.5),
                          ),
                          child: Icon(icon, color: color, size: 15),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      note.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: note.isRead
                                            ? FontWeight.w500
                                            : FontWeight.w600,
                                        fontSize: 13,
                                        letterSpacing: -0.15,
                                        color: primaryLabel,
                                      ),
                                    ),
                                  ),
                                  if (!note.isRead) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: unreadDotColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                note.message,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.35,
                                  letterSpacing: -0.05,
                                  color: note.isRead
                                      ? secondaryLabel
                                      : primaryLabel.withValues(alpha: 0.85),
                                  fontWeight: note.isRead
                                      ? FontWeight.normal
                                      : FontWeight.w500,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                pht.formatRelative(note.createdAt),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: tertiaryLabel,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isHovered) ...[
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: secondaryLabel,
                            ),
                            onPressed: () {
                              ref
                                  .read(notificationsProvider.notifier)
                                  .deleteNotification(note.id);
                            },
                            padding: const EdgeInsets.all(2),
                            constraints: const BoxConstraints(),
                            splashRadius: 12,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );

            if (!kIsWeb && Platform.isAndroid) {
              return Dismissible(
                key: ValueKey(note.id),
                direction: DismissDirection.horizontal,
                onDismissed: (_) {
                  ref
                      .read(notificationsProvider.notifier)
                      .deleteNotification(note.id);
                },
                background: Container(
                  color: const Color(0xFFFF3B30),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: const Icon(Icons.delete_outline, color: Colors.white),
                ),
                secondaryBackground: Container(
                  color: const Color(0xFFFF3B30),
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: const Icon(Icons.delete_outline, color: Colors.white),
                ),
                child: itemWidget,
              );
            }

            return itemWidget;
          },
        ),
      ),
    );
  }
}
