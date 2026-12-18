part of 'components.dart';

/// Apple's Liquid Glass navigation chrome uses the full refraction pipeline
/// on iOS. Other platforms and widget tests keep the lightweight shader.
GlassQuality _glassQuality(BuildContext context) {
  return Theme.of(context).platform == TargetPlatform.iOS
      ? GlassQuality.premium
      : GlassQuality.standard;
}

class BlurEffect extends StatelessWidget {
  final Widget child;

  final double blur;

  final BorderRadius? borderRadius;

  const BlurEffect({
    required this.child,
    this.borderRadius,
    this.blur = 15,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      useOwnLayer: true,
      quality: _glassQuality(context),
      shape: LiquidRoundedSuperellipse(
        borderRadius: borderRadius?.topLeft.x ?? 18,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// Shared surface recipe for popover-style overlays (menus, flyouts, popups,
/// side bars). Blurred, elevated, and outlined in dark mode, using the M3
/// shape tokens so every overlay reads as the same family of surface.
class PopoverSurface extends StatelessWidget {
  const PopoverSurface({
    required this.child,
    this.radius = AppRadius.sm,
    this.opacity = 0.92,
    this.elevation = 8,
    super.key,
  });

  final Widget child;
  final double radius;
  final double opacity;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      useOwnLayer: true,
      quality: _glassQuality(context),
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
