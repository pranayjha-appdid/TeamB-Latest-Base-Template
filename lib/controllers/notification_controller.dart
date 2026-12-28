import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:permission_handler/permission_handler.dart';

class NotificationController extends GetxController implements GetxService {
  String? savedFcmToken;
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  Future<void> notificationInitMethod() async {
    await requestNotificationPermission();
    FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    final fcmToken = await FirebaseMessaging.instance.getToken();
    if (fcmToken != null) {
      log(fcmToken, name: "FCM TOKEN");
      savedFcmToken = fcmToken;
      update();
      log(fcmToken, name: "FCM TOKEN");
    }
    await initializeNotifications();
    await initializeFirebaseMessaging();
  }

  Future<void> requestNotificationPermission() async {
    final status = await Permission.notification.request();
    log('Notification permission status: $status', name: 'Permission');
  }

  RemoteMessage? _pendingInitialMessage;

  RemoteMessage? get pendingInitialMessage => _pendingInitialMessage;

  void updatePendingMessage(RemoteMessage? pendingmessage) {
    _pendingInitialMessage = pendingmessage;
    update();
  }

  Future<void> initializeFirebaseMessaging() async {
    await FirebaseMessaging.instance.requestPermission();

    FirebaseMessaging.instance.getInitialMessage().then((RemoteMessage? message) {
      if (message != null) {
        log('App opened from terminated state with data: ${message.data}', name: 'FCM');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          updatePendingMessage(message);
        });
      }
    });

    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      log('Foreground notification received: ${message.toMap().toString()}', name: 'FCM');
      Timer.run(() {
        handleForgroundmessage(message);
      });
      if (Platform.isAndroid) {
        showLocalNotification(message);
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      log('Notification opened: ${message.notification?.apple?.sound?.name}', name: 'FCM');
      handleMessageNavigation(message);
    });
  }

  Future<void> initializeNotifications() async {
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );

    const DarwinInitializationSettings iosSettings = DarwinInitializationSettings();

    const InitializationSettings settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await flutterLocalNotificationsPlugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (NotificationResponse notificationResponse) async {
        // Handle notification tap on iOS/Android
        log(
          "Notification tapped with payload: ${notificationResponse.payload}",
          name: "LocalNotification",
        );

        if (notificationResponse.payload != null) {
          final Map<String, dynamic> data = jsonDecode(notificationResponse.payload!);

          handleMessageNavigation(RemoteMessage(data: data));
        }
      },
    );
  }

  Future<void> showLocalNotification(RemoteMessage message) async {
    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'channel_id',
      'channel_name',
      importance: Importance.high,
      priority: Priority.high,
    );

    DarwinNotificationDetails iosDetails = DarwinNotificationDetails();

    NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final Map<String, dynamic> payload = Map<String, dynamic>.from(message.data);

    if (message.notification?.title != null) {
      await flutterLocalNotificationsPlugin.show(
        0,
        message.notification?.title,
        message.notification?.body,
        platformDetails,
        payload: jsonEncode(payload),
      );
    }
  }

  void handleMessageNavigation(RemoteMessage message) {
    log(message.toMap().toString(), name: "Message");
    // final service = serviceFromNotification(message);
    // final orderId = int.tryParse(message.data['orderId']?.toString() ?? '');

    // if (orderId == null || service == null) {
    //   return;
    // }
    // // final dashboardController = Get.find<DashBoardController>();
    // dashboardController.selectService(service);
    // final detailScreen = service.buildOrderDetail(orderId);
    // if (detailScreen == null) {
    //   return;
    // }
    // Navigator.push(navigatorKey.currentContext!, getCustomRoute(child: detailScreen));
  }
  // void handleMessageNavigation(RemoteMessage message) {
  //   log(message.toMap().toString(), name: "Message");
  //   final orderId = int.tryParse(message.data['OrderId']?.toString() ?? '',);
  //   final service = serviceFromNotification(message);
  //   if (orderId == null || service == null) {
  //     return;
  //   }
  //   final dashboardController = Get.find<DashBoardController>();
  //   dashboardController.selectService(service);
  //   final detailScreen = service.buildOrderDetail(orderId);
  //
  //   if (detailScreen == null) {
  //     return;
  //   }
  //   Navigator.push(navigatorKey.currentContext!, getCustomRoute(child: detailScreen,),);
  //   // String? orderId = message.data["order_id"];
  //   // if (orderId != null) {
  //   //   int id = int.parse(orderId);
  //   //   Navigator.push(navigatorKey.currentContext!, getCustomRoute(child: FoodOrderDetailScreen(id: id)));
  //   // }
  // }

  Future<void> handleForgroundmessage(RemoteMessage message) async {
    // final service = serviceFromNotification(message);
    // if (service == null) return;
    // log('Foreground notification: ${service.name}', name: 'FCM');
    _notificationStreamController.add(message);
  }

  // ServiceType? serviceFromNotification(RemoteMessage message) {
  //   final type = message.data['service']?.toString();
  // }

  final StreamController<RemoteMessage> _notificationStreamController =
      StreamController<RemoteMessage>.broadcast();

  Stream<RemoteMessage> get notificationStream => _notificationStreamController.stream;
}
