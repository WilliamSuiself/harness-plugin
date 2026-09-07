import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// 提醒能否"到点真的弹出来"依赖的几个开关的当前状态。踩坑记录：实测在
/// OPPO/ColorOS 上用"不精确闹钟"（inexactAllowWhileIdle）设置的提醒，
/// schedule() 调用成功、pendingNotificationRequests() 也能查到，但到点
/// 从来没有真正 post 过通知——国产 ROM 的后台省电策略会把这类"不精确"
/// 的调度直接吞掉。改用"精确闹钟"（exactAllowWhileIdle）+ 引导用户关闭
/// 电池优化，是目前能做到的最大努力（仍然无法 100% 保证——OEM 后台策略
/// 不是标准 Android API 能完全绕开的）。
class ReminderPermissionStatus {
  final bool notificationsGranted;
  final bool exactAlarmGranted;
  final bool batteryOptimizationIgnored;
  const ReminderPermissionStatus({
    required this.notificationsGranted,
    required this.exactAlarmGranted,
    required this.batteryOptimizationIgnored,
  });
  bool get allGood => notificationsGranted && exactAlarmGranted && batteryOptimizationIgnored;
}

/// 提醒技能（PRD §4.2.1 `set_reminder`）。
///
/// v1 范围：
///   - 用系统本地通知（flutter_local_notifications），不是真正的日历事件
///     （不需要 CalendarProvider 权限，实现和测试成本低很多）
///   - 用"精确闹钟"（AndroidScheduleMode.exactAllowWhileIdle）换取尽量准时
///     触发，如果 Android 12+ 没有精确闹钟权限则自动退回不精确模式（能设
///     置成功但可能延迟/被系统吞掉，见上面 [ReminderPermissionStatus] 的注释）
///   - 没有"取消提醒""编辑提醒"的 UI，先把"设置成功"这条路走通
class ReminderService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static int _nextId = 1000; // 跟 companion 其它通知 id 分开一个区段

  /// 应用内提醒通道：App 进程活着（前台/未被冻结）时，到点由这里的 Timer
  /// 直接把提醒内容推给 UI 层（弹卡片 + TTS 朗读），不经过系统通知。
  /// 实测 ColorOS 上系统通知会被各种省电/静音策略吞掉或延迟，这条通道
  /// 是唯一 100% 可控的"用户一定看得到"路径——代价是进程死了就不触发，
  /// 所以系统通知仍然保留作为后台兜底。
  static final _dueInApp = StreamController<String>.broadcast();

  /// 到点的提醒内容流（App 进程内触发）。订阅方负责弹 UI。
  static Stream<String> get dueRemindersInApp => _dueInApp.stream;

  static Future<void> _ensureInit() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    // 没有做"读取设备真实时区"这一步（需要额外的 flutter_timezone 包获取
    // IANA 时区名），先固定用本地系统时区的默认地址——多数场景下够用，
    // 只有跨时区旅行时可能算错，v1 先不处理。
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings();
    await _plugin.initialize(
      settings: const InitializationSettings(android: androidInit, iOS: iosInit),
    );

    if (Platform.isAndroid) {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidPlugin?.requestNotificationsPermission();
      // ignore: avoid_print
      print('[reminder] notifications permission granted=$granted');
    }
    _initialized = true;
  }

  /// 查当前"提醒能不能稳定触发"相关的权限/开关状态，只读不弹窗——弹系统
  /// 设置页这个动作要由用户主动点按钮触发（见 [requestReliableDelivery]）。
  static Future<ReminderPermissionStatus> checkPermissions() async {
    if (!Platform.isAndroid) {
      return const ReminderPermissionStatus(
        notificationsGranted: true,
        exactAlarmGranted: true,
        batteryOptimizationIgnored: true,
      );
    }
    final notif = await ph.Permission.notification.status;
    final exact = await ph.Permission.scheduleExactAlarm.status;
    final battery = await ph.Permission.ignoreBatteryOptimizations.status;
    return ReminderPermissionStatus(
      notificationsGranted: notif.isGranted,
      exactAlarmGranted: exact.isGranted,
      batteryOptimizationIgnored: battery.isGranted,
    );
  }

  /// 跳系统设置页，让用户手动打开"精确闹钟"和"忽略电池优化"——这两个是
  /// Android 明确要求必须用户自己点的敏感权限，app 拿不到静默授权。
  static Future<void> requestReliableDelivery() async {
    if (!Platform.isAndroid) return;
    await ph.Permission.scheduleExactAlarm.request();
    await ph.Permission.ignoreBatteryOptimizations.request();
  }

  /// 在 [when] 时刻弹一条内容为 [content] 的提醒通知。
  ///
  /// 返回 true 表示用上了精确闹钟（更可靠），false 表示没有精确闹钟权限、
  /// 已自动退回不精确模式（调用方可以借此提示用户去开权限）。
  static Future<bool> schedule({
    required DateTime when,
    required String content,
  }) async {
    await _ensureInit();

    const androidDetails = AndroidNotificationDetails(
      'companion_reminders',
      '记忆宠物提醒',
      channelDescription: '你让记忆宠物帮你设置的提醒',
      importance: Importance.high,
      priority: Priority.high,
      // 闹钟式提醒：锁屏/熄屏时也全屏弹出来，而不是只闪一下横幅就收进
      // 通知栏（实测 ColorOS 上横幅几秒就消失，用户很容易错过）。
      fullScreenIntent: true,
      category: AndroidNotificationCategory.alarm,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );

    final tzWhen = tz.TZDateTime.from(when, tz.local);
    // ignore: avoid_print
    print('[reminder] scheduling id=$_nextId when(local DateTime)=$when '
        'when(tz)=$tzWhen now(tz)=${tz.TZDateTime.now(tz.local)}');

    var usedExact = true;
    try {
      await _plugin.zonedSchedule(
        id: _nextId,
        title: '记忆宠物提醒你',
        body: content,
        scheduledDate: tzWhen,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (e) {
      // 没有精确闹钟权限时 Android 12+ 会抛异常（exact_alarms_not_permitted）
      // ——退回不精确模式，至少保证"设置这个动作"不失败。
      // ignore: avoid_print
      print('[reminder] exact schedule failed, falling back to inexact: $e');
      usedExact = false;
      await _plugin.zonedSchedule(
        id: _nextId,
        title: '记忆宠物提醒你',
        body: content,
        scheduledDate: tzWhen,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    _nextId++;

    // 应用内通道：进程活着时到点直接发内容给 UI。App 被系统杀掉/冻结时
    // 这个 Timer 不会跑（那时就靠上面的系统通知兜底）。
    final delay = when.difference(DateTime.now());
    if (!delay.isNegative) {
      Timer(delay, () => _dueInApp.add(content));
    }

    final pending = await _plugin.pendingNotificationRequests();
    // ignore: avoid_print
    print('[reminder] pending notifications count=${pending.length} usedExact=$usedExact');
    return usedExact;
  }
}
