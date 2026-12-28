import 'dart:async';
import 'package:flutter/material.dart';

/// Only the fit selector overlays the picture. Keep it visible during a press.
class VideoControlsSurface extends StatefulWidget {
  const VideoControlsSurface({
    super.key,
    required this.child,
    required this.shortcuts,
    required this.onFullscreen,
    this.onTap,
  });
  final Widget child;
  final Map<ShortcutActivator, VoidCallback> shortcuts;
  final VoidCallback onFullscreen;
  final VoidCallback? onTap;

  @override
  State<VideoControlsSurface> createState() => _VideoControlsSurfaceState();
}

class _VideoControlsSurfaceState extends State<VideoControlsSurface> {
  final _pointers = <int>{};
  Timer? _hideTimer;
  bool _visible = false, _inside = false;

  void _show() {
    if (!_visible) setState(() => _visible = true);
    _hideTimer?.cancel();
    if (_pointers.isEmpty) {
      _hideTimer = Timer(const Duration(seconds: 3), _hide);
    }
  }

  void _hide() {
    if (mounted && _pointers.isEmpty && _visible) {
      setState(() => _visible = false);
    }
  }

  void _release(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_inside) {
      _show();
    } else {
      _hide();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final shortcut in widget.shortcuts.entries)
        shortcut.key: () {
          _show();
          shortcut.value();
        },
    },
    child: Focus(
      autofocus: true,
      child: MouseRegion(
        onEnter: (_) {
          _inside = true;
          _show();
        },
        onHover: (_) => _show(),
        onExit: (_) {
          _inside = false;
          _hide();
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            _pointers.add(event.pointer);
            _show();
          },
          onPointerMove: (_) => _show(),
          onPointerUp: _release,
          onPointerCancel: _release,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                onDoubleTap: widget.onFullscreen,
              ),
              AnimatedOpacity(
                key: const ValueKey('video-controls-opacity'),
                opacity: _visible ? 1 : 0,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                child: IgnorePointer(
                  ignoring: !_visible,
                  child: ExcludeFocus(
                    excluding: !_visible,
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Material(
                            color: const Color(0xA6000000),
                            shape: const StadiumBorder(),
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: widget.child,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
