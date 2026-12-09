import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../web/browser.dart';

/// A notification that arrived while the app was open.
class PushMessage {
  const PushMessage({required this.title, required this.body});

  final String title;
  final String body;
}

enum PushState {
  /// This build has no Firebase project, so no notifications.
  unavailable,

  /// Not asked yet, or the phone has not answered.
  unknown,

  /// The person said no in the phone's settings.
  denied,
  on,
}

/// Push notifications for whoever is signed in on this phone.
abstract class PushService extends ChangeNotifier {
  PushState get state;

  /// Notifications that arrive while the app is open, so screens can refresh. They are shown
  /// in the phone's notification bar either way.
  Stream<PushMessage> get messages;

  /// Asks for permission if needed and registers this phone for the signed-in person. In the
  /// web app, browsers (iPhone above all) only ask from a tap, so [fromTap] says whether the
  /// person just tapped a button; otherwise the app only registers if already allowed.
  Future<void> register({bool fromTap = false});

  /// Before signing out: this phone stops receiving the person's notifications.
  Future<void> unregister();
}

/// Tests and builds without Firebase.
class NoPush extends PushService {
  @override
  PushState get state => PushState.unavailable;

  @override
  Stream<PushMessage> get messages => const Stream.empty();

  @override
  Future<void> register({bool fromTap = false}) async {}

  @override
  Future<void> unregister() async {}
}

/// Firebase Cloud Messaging. The server's send-notifications function reads the token
/// this registers in the devices table.
class FirebasePush extends PushService {
  FirebasePush(this._db);

  final SupabaseClient _db;
  final _messages = StreamController<PushMessage>.broadcast();
  PushState _state = PushState.unknown;
  String? _token;
  bool _started = false;

  /// The Android channel every notification goes through. High importance, so it pops up
  /// at the top of the screen with sound. Its id is also in AndroidManifest.xml, for the
  /// notifications the phone shows itself while the app is closed.
  static const _channel = AndroidNotificationChannel(
    'raeed_alerts',
    'تنبيهات رائد',
    description: 'الحصص، الغيابات، الملاحظات والإخبارات',
    importance: Importance.high,
  );
  final _local = FlutterLocalNotificationsPlugin();
  int _shown = 0;

  Future<void> _startLocal() async {
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_raeed'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    await _local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);
    // iPhone shows the notification itself while the app is open.
    await FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
  }

  /// Android shows nothing for a push that arrives while the app is open, so the app puts
  /// it in the notification bar itself.
  Future<void> _showOnPhone(String title, String body) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _local.show(
        id: _shown++ % 1000,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.id,
            _channel.name,
            channelDescription: _channel.description,
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(body),
          ),
        ),
      );
    } catch (e) {
      debugPrint('push show failed: $e');
    }
  }

  /// Starts Firebase when this build has a project. Returns [NoPush] otherwise, or when
  /// Firebase fails to start.
  static Future<PushService> create(SupabaseClient db) async {
    if (!AppConfig.pushConfigured) return NoPush();
    if (kIsWeb && (!AppConfig.webPushConfigured || !Browser.notificationsSupported)) return NoPush();
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: AppConfig.firebaseApiKey,
          appId: kIsWeb ? AppConfig.firebaseWebAppId : AppConfig.firebaseAppId,
          messagingSenderId: AppConfig.firebaseSenderId,
          projectId: AppConfig.firebaseProjectId,
        ),
      );
      return FirebasePush(db);
    } catch (e) {
      debugPrint('push unavailable: $e');
      return NoPush();
    }
  }

  @override
  PushState get state => _state;

  @override
  Stream<PushMessage> get messages => _messages.stream;

  @override
  Future<void> register({bool fromTap = false}) async {
    try {
      final messaging = FirebaseMessaging.instance;
      _state = kIsWeb ? await _webPermission(fromTap) : await _phonePermission(messaging);
      notifyListeners();
      if (_state != PushState.on) return;
      if (!_started) {
        _started = true;
        if (!kIsWeb) await _startLocal();
        FirebaseMessaging.onMessage.listen((m) {
          final n = m.notification;
          if (n == null) return;
          if (kIsWeb) {
            Browser.showNotification(n.title ?? '', n.body ?? '');
          } else {
            _showOnPhone(n.title ?? '', n.body ?? '');
          }
          _messages.add(PushMessage(title: n.title ?? '', body: n.body ?? ''));
        });
        messaging.onTokenRefresh.listen(_save);
      }
      final token = await messaging.getToken(vapidKey: kIsWeb ? AppConfig.firebaseVapidKey : null);
      if (token != null) await _save(token);
    } catch (e) {
      // No connection or no Play services: try again next time the app opens.
      debugPrint('push register failed: $e');
    }
  }

  Future<PushState> _phonePermission(FirebaseMessaging messaging) async {
    final settings = await messaging.requestPermission();
    return switch (settings.authorizationStatus) {
      AuthorizationStatus.authorized || AuthorizationStatus.provisional => PushState.on,
      AuthorizationStatus.denied => PushState.denied,
      _ => PushState.unknown,
    };
  }

  /// The browser's own question comes first, with nothing awaited before it: Safari only
  /// shows it while the tap is still fresh.
  Future<PushState> _webPermission(bool fromTap) async {
    var permission = Browser.notificationPermission;
    if (permission == 'default' && fromTap) permission = await Browser.requestNotificationPermission();
    return switch (permission) {
      'granted' => PushState.on,
      'denied' => PushState.denied,
      _ => PushState.unknown,
    };
  }

  static String get _platform => kIsWeb
      ? 'web'
      : defaultTargetPlatform == TargetPlatform.iOS
          ? 'ios'
          : 'android';

  Future<void> _save(String token) async {
    _token = token;
    if (_db.auth.currentUser == null) return;
    await _db.rpc<void>(
      'register_device',
      params: {'p_token': token, 'p_platform': _platform},
    );
  }

  @override
  Future<void> unregister() async {
    final token = _token;
    if (token == null) return;
    try {
      await _db.from('devices').delete().eq('push_token', token);
    } catch (_) {
      // Offline: the server forgets the token when Firebase reports it gone.
    }
  }
}

class PushScope extends InheritedNotifier<PushService> {
  const PushScope({super.key, required PushService push, required super.child}) : super(notifier: push);

  static PushService of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PushScope>()!.notifier!;

  static PushService read(BuildContext context) => context.getInheritedWidgetOfExactType<PushScope>()!.notifier!;
}
