import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/log.dart';
import 'package:window_manager/window_manager.dart';

const _kTitleBarHeight = 36.0;

class WindowFrameController extends InheritedWidget {
  /// Whether the window frame is hidden.
  final bool isWindowFrameHidden;

  /// Sets the visibility of the window frame.
  final void Function(bool) setWindowFrame;

  /// Sets whether the window frame background is transparent.
  final void Function(bool) setWindowFrameBackgroundTransparent;

  /// Adds a listener that will be called when close button is clicked.
  /// The listener should return `true` to allow the window to be closed.
  final void Function(WindowCloseListener listener) addCloseListener;

  /// Removes a close listener.
  final void Function(WindowCloseListener listener) removeCloseListener;

  /// Runs the close flow (every close listener, then exit). Lets a shell that
  /// hides the frame and draws its own buttons close the window the same way.
  final void Function() requestClose;

  const WindowFrameController._create({
    required this.isWindowFrameHidden,
    required this.setWindowFrame,
    required this.setWindowFrameBackgroundTransparent,
    required this.addCloseListener,
    required this.removeCloseListener,
    required this.requestClose,
    required super.child,
  });

  @override
  bool updateShouldNotify(covariant InheritedWidget oldWidget) {
    return false;
  }
}

class WindowFrame extends StatefulWidget {
  const WindowFrame(this.child, {super.key});

  final Widget child;

  @override
  State<WindowFrame> createState() => _WindowFrameState();

  static WindowFrameController of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<WindowFrameController>()!;
  }

  /// Like [of], but returns null when there is no WindowFrame above
  /// [context] (e.g. the test VM).
  static WindowFrameController? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<WindowFrameController>();
  }
}

typedef WindowCloseListener = bool Function();

class _WindowFrameState extends State<WindowFrame> {
  bool isWindowFrameHidden = false;
  bool isWindowFrameBackgroundTransparent = false;
  bool useDarkTheme = false;
  var closeListeners = <WindowCloseListener>[];

  /// Sets the visibility of the window frame.
  void setWindowFrame(bool show) {
    if (!mounted || isWindowFrameHidden == !show) return;
    setState(() {
      isWindowFrameHidden = !show;
    });
  }

  /// Sets whether the window frame background is transparent.
  void setWindowFrameBackgroundTransparent(bool transparent) {
    if (!mounted || isWindowFrameBackgroundTransparent == transparent) return;
    setState(() {
      isWindowFrameBackgroundTransparent = transparent;
    });
  }

  /// Adds a listener that will be called when close button is clicked.
  /// The listener should return `true` to allow the window to be closed.
  void addCloseListener(WindowCloseListener listener) {
    closeListeners.add(listener);
  }

  /// Removes a close listener.
  void removeCloseListener(WindowCloseListener listener) {
    closeListeners.remove(listener);
  }

  void _onClose() {
    for (var listener in closeListeners) {
      if (!listener()) {
        return;
      }
    }
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    if (App.isMobile) return widget.child;

    Widget body = Stack(
      children: [
        Positioned.fill(
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: isWindowFrameHidden
                  ? null
                  : const EdgeInsets.only(top: _kTitleBarHeight),
            ),
            child: widget.child,
          ),
        ),
        if (!isWindowFrameHidden)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Material(
              color: isWindowFrameBackgroundTransparent
                  ? Colors.transparent
                  : null,
              child: Theme(
                data: Theme.of(
                  context,
                ).copyWith(brightness: useDarkTheme ? Brightness.dark : null),
                child: Builder(
                  builder: (context) {
                    return SizedBox(
                      height: _kTitleBarHeight,
                      child: Row(
                        children: [
                          if (App.isMacOS)
                            const DragToMoveArea(
                              child: SizedBox(
                                height: double.infinity,
                                width: 16,
                              ),
                            ).paddingRight(52)
                          else
                            const SizedBox(width: 12),
                          Expanded(
                            child: DragToMoveArea(
                              child:
                                  Text(
                                        'Venera',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color:
                                              (useDarkTheme ||
                                                  context.brightness ==
                                                      Brightness.dark)
                                              ? Colors.white
                                              : Colors.black,
                                        ),
                                      )
                                      .toAlign(Alignment.centerLeft)
                                      .paddingLeft(4 + (App.isMacOS ? 25 : 0)),
                            ),
                          ),
                          if (kDebugMode)
                            const TextButton(
                              onPressed: debug,
                              child: Text('Debug'),
                            ),
                          if (!App.isMacOS) WindowButtons(onClose: _onClose),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );

    if (App.isLinux) {
      body = VirtualWindowFrame(child: body);
    }

    return WindowFrameController._create(
      isWindowFrameHidden: isWindowFrameHidden,
      setWindowFrame: setWindowFrame,
      setWindowFrameBackgroundTransparent: setWindowFrameBackgroundTransparent,
      addCloseListener: addCloseListener,
      removeCloseListener: removeCloseListener,
      requestClose: _onClose,
      child: body,
    );
  }
}

/// The minimize / maximize / close buttons. Public so a shell that hides the
/// window frame ([WindowFrame.of(context).setWindowFrame(false)]) can draw
/// the same buttons inside its own title bar.
class WindowButtons extends StatefulWidget {
  const WindowButtons({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  State<WindowButtons> createState() => WindowButtonsState();
}

class WindowButtonsState extends State<WindowButtons> with WindowListener {
  bool isMaximized = false;

  @override
  void initState() {
    windowManager.addListener(this);
    windowManager.isMaximized().then((value) {
      if (value) {
        setState(() {
          isMaximized = true;
        });
      }
    });
    super.initState();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    setState(() {
      isMaximized = true;
    });
    super.onWindowMaximize();
  }

  @override
  void onWindowUnmaximize() {
    setState(() {
      isMaximized = false;
    });
    super.onWindowUnmaximize();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = dark ? Colors.white : Colors.black;
    final hoverColor = dark ? Colors.white30 : Colors.black12;

    return SizedBox(
      width: 138,
      height: _kTitleBarHeight,
      child: Row(
        children: [
          WindowButton(
            icon: MinimizeIcon(color: color),
            hoverColor: hoverColor,
            semanticLabel: "Minimize",
            onPressed: () async {
              bool isMinimized = await windowManager.isMinimized();
              if (isMinimized) {
                windowManager.restore();
              } else {
                windowManager.minimize();
              }
            },
          ),
          if (isMaximized)
            WindowButton(
              icon: RestoreIcon(color: color),
              hoverColor: hoverColor,
              semanticLabel: "Restore",
              onPressed: () {
                windowManager.unmaximize();
              },
            )
          else
            WindowButton(
              icon: MaximizeIcon(color: color),
              hoverColor: hoverColor,
              semanticLabel: "Maximize",
              onPressed: () {
                windowManager.maximize();
              },
            ),
          WindowButton(
            icon: CloseIcon(color: color),
            hoverIcon: CloseIcon(color: !dark ? Colors.white : Colors.black),
            hoverColor: Colors.red,
            semanticLabel: "Close",
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }
}

class WindowButton extends StatefulWidget {
  const WindowButton({
    required this.icon,
    required this.onPressed,
    required this.hoverColor,
    this.hoverIcon,
    this.semanticLabel,
    super.key,
  });

  final Widget icon;

  final void Function() onPressed;

  final Color hoverColor;

  final Widget? hoverIcon;

  /// Accessible name for this icon-only control.
  final String? semanticLabel;

  @override
  State<WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<WindowButton> {
  bool isHovering = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: MouseRegion(
        onEnter: (event) => setState(() {
          isHovering = true;
        }),
        onExit: (event) => setState(() {
          isHovering = false;
        }),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: Container(
            width: 46,
            height: double.infinity,
            decoration: BoxDecoration(
              color: isHovering ? widget.hoverColor : null,
            ),
            child: ExcludeSemantics(
              child: isHovering ? widget.hoverIcon ?? widget.icon : widget.icon,
            ),
          ),
        ),
      ),
    );
  }
}

/// Close
class CloseIcon extends StatelessWidget {
  final Color color;

  const CloseIcon({super.key, required this.color});

  @override
  Widget build(BuildContext context) => _AlignedPaint(_ClosePainter(color));
}

class _ClosePainter extends _IconPainter {
  _ClosePainter(super.color);

  @override
  void paint(Canvas canvas, Size size) {
    Paint p = getPaint(color, true);
    canvas.drawLine(const Offset(0, 0), Offset(size.width, size.height), p);
    canvas.drawLine(Offset(0, size.height), Offset(size.width, 0), p);
  }
}

/// Maximize
class MaximizeIcon extends StatelessWidget {
  final Color color;

  const MaximizeIcon({super.key, required this.color});

  @override
  Widget build(BuildContext context) => _AlignedPaint(_MaximizePainter(color));
}

class _MaximizePainter extends _IconPainter {
  _MaximizePainter(super.color);

  @override
  void paint(Canvas canvas, Size size) {
    Paint p = getPaint(color);
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width - 1, size.height - 1), p);
  }
}

/// Restore
class RestoreIcon extends StatelessWidget {
  final Color color;

  const RestoreIcon({super.key, required this.color});

  @override
  Widget build(BuildContext context) => _AlignedPaint(_RestorePainter(color));
}

class _RestorePainter extends _IconPainter {
  _RestorePainter(super.color);

  @override
  void paint(Canvas canvas, Size size) {
    Paint p = getPaint(color);
    canvas.drawRect(Rect.fromLTRB(0, 2, size.width - 2, size.height), p);
    canvas.drawLine(const Offset(2, 2), const Offset(2, 0), p);
    canvas.drawLine(const Offset(2, 0), Offset(size.width, 0), p);
    canvas.drawLine(
      Offset(size.width, 0),
      Offset(size.width, size.height - 2),
      p,
    );
    canvas.drawLine(
      Offset(size.width, size.height - 2),
      Offset(size.width - 2, size.height - 2),
      p,
    );
  }
}

/// Minimize
class MinimizeIcon extends StatelessWidget {
  final Color color;

  const MinimizeIcon({super.key, required this.color});

  @override
  Widget build(BuildContext context) => _AlignedPaint(_MinimizePainter(color));
}

class _MinimizePainter extends _IconPainter {
  _MinimizePainter(super.color);

  @override
  void paint(Canvas canvas, Size size) {
    Paint p = getPaint(color);
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      p,
    );
  }
}

/// Helpers
abstract class _IconPainter extends CustomPainter {
  _IconPainter(this.color);

  final Color color;

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AlignedPaint extends StatelessWidget {
  const _AlignedPaint(this.painter);

  final CustomPainter painter;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.center,
      child: CustomPaint(size: const Size(10, 10), painter: painter),
    );
  }
}

Paint getPaint(Color color, [bool isAntiAlias = false]) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..isAntiAlias = isAntiAlias
  ..strokeWidth = 1;

class WindowPlacement {
  final Rect rect;

  final bool isMaximized;

  const WindowPlacement(this.rect, this.isMaximized);

  Future<void> applyToWindow() async {
    if (await validate(rect)) {
      await windowManager.setBounds(rect);
      cache = WindowPlacement(rect, false);
    } else {
      await _resetToPrimary();
    }

    if (isMaximized) {
      await windowManager.maximize();
    }
  }

  Future<void> writeToFile() async {
    var file = File("${App.dataPath}/window_placement");
    await file.writeAsString(
      jsonEncode({
        'width': rect.width,
        'height': rect.height,
        'x': rect.topLeft.dx,
        'y': rect.topLeft.dy,
        'isMaximized': isMaximized,
      }),
    );
  }

  static Future<WindowPlacement> loadFromFile() async {
    try {
      var file = File("${App.dataPath}/window_placement");
      if (!file.existsSync()) {
        return defaultPlacement;
      }
      var json = jsonDecode(await file.readAsString());
      var rect = Rect.fromLTWH(
        json['x'],
        json['y'],
        json['width'],
        json['height'],
      );
      return WindowPlacement(rect, json['isMaximized']);
    } catch (e) {
      return defaultPlacement;
    }
  }

  static const defaultPlacement = WindowPlacement(
    Rect.fromLTWH(10, 10, 900, 600),
    false,
  );

  static WindowPlacement cache = defaultPlacement;

  static Timer? timer;
  static bool _busy = false;
  static bool _resetting = false;
  static Rect? _lastCheckedRect;
  static bool _lastRectValid = false;

  static void loop() async {
    timer ??= Timer.periodic(const Duration(milliseconds: 100), (timer) async {
      if (_busy || _resetting) return;
      _busy = true;
      try {
        final isMaximized = await windowManager.isMaximized();
        final isFullScreen = await windowManager.isFullScreen();
        final rect = isMaximized || isFullScreen
            ? cache.rect
            : await windowManager.getBounds();
        if (rect != _lastCheckedRect) {
          _lastRectValid = await validate(rect);
          _lastCheckedRect = rect;
        }
        if (!_lastRectValid) return;
        final placement = WindowPlacement(rect, isMaximized || isFullScreen);
        if (placement.rect != cache.rect ||
            placement.isMaximized != cache.isMaximized) {
          await placement.writeToFile();
          cache = placement;
        }
      } finally {
        _busy = false;
      }
    });
  }

  static bool overlapsDisplays(Rect rect, List<Rect> displays) {
    if (displays.isEmpty) return true;
    return displays.any((display) {
      final overlap = rect.intersect(display);
      return overlap.width >= 100 && overlap.height >= 50;
    });
  }

  static Rect _visibleArea(Display display) => Rect.fromLTWH(
    display.visiblePosition?.dx ?? 0,
    display.visiblePosition?.dy ?? 0,
    (display.visibleSize ?? display.size).width,
    (display.visibleSize ?? display.size).height,
  );

  static Future<bool> validate(Rect rect) async {
    try {
      final displays = await screenRetriever.getAllDisplays();
      return overlapsDisplays(rect, displays.map(_visibleArea).toList());
    } catch (_) {
      return true;
    }
  }

  static Future<void> _resetToPrimary() async {
    if (_resetting) return;
    _resetting = true;
    while (_busy) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    _busy = true;
    try {
      if (await windowManager.isFullScreen()) {
        await windowManager.setFullScreen(false);
      }
      if (await windowManager.isMaximized()) await windowManager.unmaximize();
      Rect? area;
      try {
        area = _visibleArea(await screenRetriever.getPrimaryDisplay());
      } catch (_) {
        // Keep recovery available when display enumeration is unavailable.
      }
      var bounds = defaultPlacement.rect;
      if (area != null) {
        final size = Size(
          bounds.width.clamp(0, area.width),
          bounds.height.clamp(0, area.height),
        );
        await windowManager.setMinimumSize(
          Size(500.0.clamp(0, area.width), 600.0.clamp(0, area.height)),
        );
        bounds = Rect.fromCenter(
          center: area.center,
          width: size.width,
          height: size.height,
        );
      }
      await windowManager.setSize(bounds.size);
      await windowManager.setBounds(bounds);
      if (area == null) await windowManager.center();
      final placement = WindowPlacement(await windowManager.getBounds(), false);
      if (await validate(placement.rect)) {
        cache = placement;
        try {
          await placement.writeToFile();
        } catch (e, s) {
          Log.error('Window placement', e, s);
        }
      }
      _lastCheckedRect = null;
    } finally {
      _busy = false;
      _resetting = false;
    }
  }
}

class VirtualWindowFrame extends StatefulWidget {
  const VirtualWindowFrame({super.key, required this.child});

  /// The [child] contained by the VirtualWindowFrame.
  final Widget child;

  @override
  State<StatefulWidget> createState() => _VirtualWindowFrameState();
}

class _VirtualWindowFrameState extends State<VirtualWindowFrame>
    with WindowListener {
  bool _isFocused = true;
  bool _isMaximized = false;
  bool _isFullScreen = false;

  @override
  void initState() {
    windowManager.addListener(this);
    super.initState();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Widget _buildVirtualWindowFrame(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_isMaximized ? 0 : 8),
        color: Colors.transparent,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.toOpacity(_isFocused ? 0.4 : 0.2),
            blurRadius: 4,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DragToResizeArea(
      enableResizeEdges: (_isMaximized || _isFullScreen) ? [] : null,
      child: Padding(
        padding: EdgeInsets.all(_isMaximized ? 0 : 4),
        child: _buildVirtualWindowFrame(context),
      ),
    );
  }

  @override
  void onWindowFocus() {
    setState(() {
      _isFocused = true;
    });
  }

  @override
  void onWindowBlur() {
    setState(() {
      _isFocused = false;
    });
  }

  @override
  void onWindowMaximize() {
    setState(() {
      _isMaximized = true;
    });
  }

  @override
  void onWindowUnmaximize() {
    setState(() {
      _isMaximized = false;
    });
  }

  @override
  void onWindowEnterFullScreen() {
    setState(() {
      _isFullScreen = true;
    });
  }

  @override
  void onWindowLeaveFullScreen() {
    setState(() {
      _isFullScreen = false;
    });
  }
}

// ignore: non_constant_identifier_names
TransitionBuilder VirtualWindowFrameInit() {
  return (_, Widget? child) {
    return VirtualWindowFrame(child: child!);
  };
}

void debug() {
  ComicSourceManager().reload();
}
