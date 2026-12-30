part of "components.dart";

void showMenuX(BuildContext context, Offset location, List<MenuEntry> entries) {
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(_MenuRoute(entries, location));
}

class _MenuRoute<T> extends PopupRoute<T> {
  final List<MenuEntry> entries;

  final Offset location;

  _MenuRoute(this.entries, this.location);

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => "menu";

  static const double _menuMinWidth = 112.0;

  static const double _menuMaxWidth = 280.0;

  double get entryHeight => App.isMobile ? 42 : 36;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final size = MediaQuery.of(context).size;
    final maxWidth = math.min(_menuMaxWidth, math.max(0.0, size.width - 20));
    final minWidth = math.min(_menuMinWidth, maxWidth);
    return CustomSingleChildLayout(
      delegate: _MenuLayoutDelegate(location: location, maxWidth: maxWidth),
      child: PopoverSurface(
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: minWidth, maxWidth: maxWidth),
          child: IntrinsicWidth(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: entries.map((e) => buildEntry(e, context)).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildEntry(MenuEntry entry, BuildContext context) {
    // Grow the row with the text scale instead of a fixed height, and use the
    // M3 body role for the entry text.
    final scaler = MediaQuery.textScalerOf(context);
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: () {
        Navigator.of(context).pop();
        entry.onClick();
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: entryHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (entry.icon != null)
                Icon(entry.icon, size: scaler.scale(18), color: entry.color),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  entry.text,
                  style: context.textTheme.bodyLarge?.copyWith(
                    color: entry.color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: animation.drive(
        Tween<double>(begin: 0, end: 1).chain(CurveTween(curve: Curves.ease)),
      ),
      child: child,
    );
  }
}

class _MenuLayoutDelegate extends SingleChildLayoutDelegate {
  const _MenuLayoutDelegate({required this.location, required this.maxWidth});

  final Offset location;

  final double maxWidth;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: math.min(maxWidth, constraints.maxWidth),
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var left = location.dx;
    if (left < 10) {
      left = 10;
    }
    if (left + childSize.width > size.width - 10) {
      left = size.width - childSize.width - 10;
    }
    if (left < 10) {
      left = 10;
    }
    var top = location.dy;
    if (top + childSize.height > size.height - 15) {
      top = size.height - childSize.height - 15;
    }
    if (top < 10) {
      top = 10;
    }
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(covariant _MenuLayoutDelegate oldDelegate) {
    return oldDelegate.location != location || oldDelegate.maxWidth != maxWidth;
  }
}

class MenuEntry {
  final String text;
  final IconData? icon;
  final Color? color;
  final void Function() onClick;

  MenuEntry({required this.text, this.icon, this.color, required this.onClick});
}
