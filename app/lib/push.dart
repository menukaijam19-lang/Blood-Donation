import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';

@pragma('vm:entry-point')
Future<void> _onBackgroundMessage(RemoteMessage message) async {}

// Firebase push notifications
class Push extends ChangeNotifier {
  Push._();
  static final Push I = Push._();

  static const _channel = AndroidNotificationChannel(
    'blood_alerts',
    'Blood asks and requests',
    description:
        'Blood needed near you, asks, offers and donation confirmations',
    importance: Importance.high,
  );

  final _local = FlutterLocalNotificationsPlugin();
  bool available = false;
  String? _token;

  void Function(Map<String, dynamic> data)? onOpen;

  // tapped before home screen was ready
  Map<String, dynamic>? pending;

  Future<void> init() async {
    try {
      await Firebase.initializeApp().timeout(const Duration(seconds: 5));
    } catch (_) {
      // slow first start (or no google-services.json); register() tries again
      return;
    }
    await _setup();
  }

  bool _settingUp = false;
  Future<void> _setup() async {
    if (available || _settingUp) return;
    _settingUp = true;
    try {
      await _setupHandlers();
    } finally {
      _settingUp = false;
    }
  }

  Future<void> _setupHandlers() async {
    FirebaseMessaging.onBackgroundMessage(_onBackgroundMessage);
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_blood'),
      ),
      onDidReceiveNotificationResponse: (r) {
        final p = r.payload;
        if (p != null) _open(jsonDecode(p) as Map<String, dynamic>);
      },
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);

    // foreground messages are not shown by android
    FirebaseMessaging.onMessage.listen(_showInBar);
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(m.data));
    final first = await FirebaseMessaging.instance.getInitialMessage();
    if (first != null) pending = first.data;
    // ignore: deprecated_member_use
    FirebaseMessaging.instance.onTokenRefresh.listen((t) {
      _token = t;
      _save(t);
    });
    available = true;
  }

  void _open(Map<String, dynamic> data) {
    final f = onOpen;
    if (f == null) {
      pending = data;
    } else {
      f(data);
    }
  }

  Future<void> _showInBar(RemoteMessage m) async {
    final n = m.notification;
    if (n == null) return;
    await _local.show(
      id: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
      title: n.title,
      body: n.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_blood',
          color: const Color(0xFFB3261E),
          styleInformation: BigTextStyleInformation(n.body ?? ''),
        ),
      ),
      payload: jsonEncode(m.data),
    );
  }

  Future<bool> register() async {
    if (!Session.I.loggedIn) return false;
    if (!available) {
      try {
        await Firebase.initializeApp().timeout(const Duration(seconds: 20));
        await _setup();
      } catch (_) {}
    }
    if (!available) return false;
    try {
      final st = await FirebaseMessaging.instance.requestPermission();
      notifyListeners();
      if (st.authorizationStatus == AuthorizationStatus.denied) return false;
      // ignore: deprecated_member_use
      final t = await FirebaseMessaging.instance.getToken();
      if (t == null) return false;
      _token = t;
      await _save(t);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _save(String token) async {
    if (!Session.I.loggedIn) return;
    try {
      await Session.I.put('/api/me/push-token', {'token': token});
    } catch (_) {}
  }

  Future<void> unregister() async {
    final t = _token;
    _token = null;
    if (t == null || !Session.I.loggedIn) return;
    try {
      await Session.I
          .delete('/api/me/push-token?token=${Uri.encodeQueryComponent(t)}')
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  // null = firebase not set up
  Future<bool?> enabled() async {
    if (!available) return null;
    final st = await FirebaseMessaging.instance.getNotificationSettings();
    return st.authorizationStatus == AuthorizationStatus.authorized ||
        st.authorizationStatus == AuthorizationStatus.provisional;
  }
}
