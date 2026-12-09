/// Native builds: there is no browser.
abstract final class Browser {
  /// This browser can show notifications from a web app.
  static bool get notificationsSupported => false;

  /// An iPhone or iPad in Safari, not yet added to the Home Screen. iOS only allows
  /// notifications for web apps opened from the Home Screen icon.
  static bool get needsHomeScreen => false;

  /// 'default' (not asked), 'granted' or 'denied'.
  static String get notificationPermission => 'denied';

  /// Asks the person. On iPhone this must run straight from a tap.
  static Future<String> requestNotificationPermission() async => 'denied';

  /// Shows a notification while the app is open (the browser shows nothing itself then).
  static Future<void> showNotification(String title, String body) async {}
}
