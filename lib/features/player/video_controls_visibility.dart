import 'dart:async';

import 'package:flutter/foundation.dart';

/// Owns the fullscreen overlay's one-shot inactivity timeout.
class VideoControlsVisibility extends ChangeNotifier {
  static const timeout = Duration(seconds: 5);

  final _pointers = <int>{};
  Timer? _timer;
  bool _visible = true;
  bool _focused = false;
  bool _keyboard = false;
  bool _accessible = false;
  bool _menuOpen = false;

  bool get visible => _visible;
  bool get _keepVisible =>
      (_focused && _keyboard) ||
      _accessible ||
      _menuOpen ||
      _pointers.isNotEmpty;

  void restartTimeout() {
    _timer?.cancel();
    _timer = null;
    if (!_visible || _keepVisible) return;
    _timer = Timer(timeout, () {
      _timer = null;
      _visible = false;
      notifyListeners();
    });
  }

  void show() {
    if (!_visible) {
      _visible = true;
      notifyListeners();
    }
    restartTimeout();
  }

  void toggle() {
    if (_visible && !_keepVisible) {
      _timer?.cancel();
      _timer = null;
      _visible = false;
      notifyListeners();
    } else {
      show();
    }
  }

  void focusChanged(bool focused) {
    _focused = focused;
    if (focused && _keyboard) {
      show();
    } else {
      restartTimeout();
    }
  }

  void keyboardActivity() {
    _keyboard = true;
    restartTimeout();
  }

  void pointerDown(int pointer) {
    _keyboard = false;
    _pointers.add(pointer);
    restartTimeout();
  }

  void pointerEnded(int pointer) {
    _pointers.remove(pointer);
    restartTimeout();
  }

  void accessibleNavigationChanged(bool accessible) {
    if (_accessible == accessible) return;
    _accessible = accessible;
    if (accessible) {
      show();
    } else {
      restartTimeout();
    }
  }

  void menuChanged(bool open) {
    _menuOpen = open;
    show();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
