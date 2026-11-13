import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

const AndroidNotificationChannel _updatesChannel = AndroidNotificationChannel(
  'rawang_updates',
  'Rawang Melodies updates',
  description: 'New tracks, albums, singers, and announcements',
  importance: Importance.high,
  playSound: true,
);

Future<void> _configureLocalNotifications(
  FlutterLocalNotificationsPlugin plugin,
) async {
  const settings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  );
  await plugin.initialize(settings: settings);
  await plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(_updatesChannel);
}

Future<void> _showRemoteNotification(
  FlutterLocalNotificationsPlugin plugin,
  RemoteMessage message,
) async {
  final notification = message.notification;
  final rawTitle = notification?.title ?? message.data['title']?.toString();
  final rawBody = notification?.body ?? message.data['body']?.toString();
  if ((rawTitle == null || rawTitle.trim().isEmpty) &&
      (rawBody == null || rawBody.trim().isEmpty)) {
    return;
  }

  final title = rawTitle == null || rawTitle.trim().isEmpty
      ? 'Rawang Melodies'
      : rawTitle;
  final body = rawBody ?? '';
  final id =
      (message.messageId ?? DateTime.now().microsecondsSinceEpoch.toString())
          .hashCode;

  await plugin.show(
    id: id,
    title: title,
    body: body,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _updatesChannel.id,
        _updatesChannel.name,
        channelDescription: _updatesChannel.description,
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(body, contentTitle: title),
      ),
    ),
  );
}

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (defaultTargetPlatform != TargetPlatform.android) return;

  try {
    WidgetsFlutterBinding.ensureInitialized();
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
    final plugin = FlutterLocalNotificationsPlugin();
    await _configureLocalNotifications(plugin);
    await _showRemoteNotification(plugin, message);
  } catch (e) {
    debugPrint('Background push notification failed: $e');
  }
}

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  static const String allUsersTopic = 'all_users';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  static void registerBackgroundHandler() {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  Future<void> initialize() async {
    if (_initialized || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _initialized = true;

    try {
      await _configureLocalNotifications(_localNotifications);

      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint('Notification permission: ${permission.authorizationStatus}');
      await messaging.subscribeToTopic(allUsersTopic);
      debugPrint('Subscribed to $allUsersTopic');

      FirebaseMessaging.onMessage.listen((message) {
        unawaited(_showRemoteNotification(_localNotifications, message));
      });
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        debugPrint('Notification opened: ${message.data}');
      });
    } catch (e) {
      debugPrint('Push notification initialization failed: $e');
    }
  }
}
