import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Web builds: answers from the browser.
abstract final class Browser {
  static bool get notificationsSupported =>
      web.window.has('Notification') && web.window.has('PushManager') && web.window.navigator.has('serviceWorker');

  static bool get _isAppleMobile {
    final nav = web.window.navigator;
    final ua = nav.userAgent;
    // iPadOS reports itself as a Mac with a touch screen.
    return RegExp('iPhone|iPad|iPod').hasMatch(ua) || (ua.contains('Macintosh') && nav.maxTouchPoints > 1);
  }

  static bool get _standalone {
    // Safari's own flag for "opened from the Home Screen".
    final standalone = web.window.navigator.getProperty<JSAny?>('standalone'.toJS);
    if (standalone != null && standalone.isA<JSBoolean>() && (standalone as JSBoolean).toDart) return true;
    return web.window.matchMedia('(display-mode: standalone)').matches;
  }

  static bool get needsHomeScreen => _isAppleMobile && !_standalone;

  static String get notificationPermission =>
      notificationsSupported ? web.Notification.permission : 'denied';

  static Future<String> requestNotificationPermission() async {
    if (!notificationsSupported) return 'denied';
    try {
      return (await web.Notification.requestPermission().toDart).toDart;
    } catch (_) {
      return web.Notification.permission;
    }
  }

  static Future<void> showNotification(String title, String body) async {
    if (!notificationsSupported || web.Notification.permission != 'granted') return;
    try {
      final registration = await web.window.navigator.serviceWorker.ready.toDart;
      await registration
          .showNotification(
            title,
            web.NotificationOptions(body: body, icon: 'icons/Icon-192.png', dir: 'rtl', lang: 'ar'),
          )
          .toDart;
    } catch (_) {
      // Nothing to do: the bell and the lists still show it.
    }
  }
}
