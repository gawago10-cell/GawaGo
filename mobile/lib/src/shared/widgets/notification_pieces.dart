import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';

// Pieces of the website's notification cards (main.css
// .household-notification-item, .worker-notification-item,
// .household-notification-menu*), shared by the household and worker
// Notifications pages.

/// A notification's title (the web's h2.h6 in the card).
const notificationTitleStyle = TextStyle(
  fontFamily: GawaGoColors.fontHeading,
  fontSize: 16,
  height: 1.2,
  fontWeight: FontWeight.w500,
  letterSpacing: -0.16,
  color: GawaGoColors.ink,
);

/// The card shape the web gives a notification: a 4 px left edge (green
/// while unread), square on the left and rounded on the right; white with a
/// shadow while unread, beige once read.
class NotificationCardFrame extends StatelessWidget {
  const NotificationCardFrame({
    super.key,
    required this.unread,
    required this.child,
  });

  final bool unread;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.horizontal(right: Radius.circular(14));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: unread
            ? const [
                BoxShadow(
                  color: GawaGoColors.line,
                  blurRadius: 16.5,
                  offset: Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: unread ? GawaGoColors.surface : GawaGoColors.surfaceMuted,
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 4,
                  color: unread ? GawaGoColors.primary : Colors.transparent,
                ),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The web's small green "New" tag (.worker-notification-new).
class NotificationNewPill extends StatelessWidget {
  const NotificationNewPill({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        color: GawaGoColors.primary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'New',
        style: TextStyle(
          fontSize: 11.52,
          height: 1.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.23,
          color: GawaGoColors.onPrimary,
        ),
      ),
    );
  }
}

/// The 40 px round ⋮ button and its small white menu: an optional first
/// item ([firstLabel], "Mark as read" or "View details") and a red "Delete".
class NotificationMenuButton extends StatelessWidget {
  const NotificationMenuButton({
    super.key,
    required this.tooltip,
    required this.enabled,
    required this.onDelete,
    this.firstLabel,
    this.onFirst,
  });

  /// "Actions for <title>", the web's aria-label.
  final String tooltip;
  final bool enabled;
  final String? firstLabel;
  final VoidCallback? onFirst;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    const itemStyle = TextStyle(
      fontFamily: GawaGoColors.fontBody,
      fontSize: 16,
      fontWeight: FontWeight.w800,
      letterSpacing: 0,
      color: GawaGoColors.ink,
    );
    return PopupMenuButton<String>(
      tooltip: tooltip,
      enabled: enabled,
      padding: EdgeInsets.zero,
      offset: const Offset(0, 45.6),
      color: Colors.white,
      elevation: 6,
      shadowColor: const Color(0x2E10251A),
      menuPadding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 150, maxWidth: 150),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: GawaGoColors.border),
      ),
      popUpAnimationStyle: AnimationStyle.noAnimation,
      onSelected: (value) => value == 'first' ? onFirst?.call() : onDelete(),
      itemBuilder: (_) => [
        if (firstLabel != null)
          PopupMenuItem(
            value: 'first',
            height: 45.6,
            padding: const EdgeInsets.symmetric(horizontal: 13.6),
            child: Text(firstLabel!, style: itemStyle),
          ),
        PopupMenuItem(
          value: 'delete',
          height: 45.6,
          padding: const EdgeInsets.symmetric(horizontal: 13.6),
          child: Text(
            'Delete',
            style: itemStyle.copyWith(color: const Color(0xFFB42318)),
          ),
        ),
      ],
      child: const SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: Icon(Icons.more_vert, size: 26, color: GawaGoColors.ink),
        ),
      ),
    );
  }
}
