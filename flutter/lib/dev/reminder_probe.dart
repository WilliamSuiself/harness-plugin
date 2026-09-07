import 'package:flutter/material.dart';

import '../companion/skills/reminder_service.dart';

/// 临时真机探针：不经过 UI/ASR，直接调 ReminderService 排两个提醒
/// （一个相对时间、一个绝对时间），用来验证"通知到点真的会弹出来"这条
/// 链路。测试完这个文件可以删掉，不进产品代码。
///
/// 跑法：flutter run -t lib/dev/reminder_probe.dart -d 设备ID
/// 验证：adb shell dumpsys notification --noredact | grep memorypets
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.now();
  // 相对时间：70 秒后（给 app 启动 + 权限弹窗留余量）
  final relWhen = now.add(const Duration(seconds: 70));
  // 绝对时间：下一个整分（跨分钟边界，模拟"提醒我HH:MM"的场景）
  final absWhen = DateTime(now.year, now.month, now.day, now.hour, now.minute + 2);

  final perm = await ReminderService.checkPermissions();
  // ignore: avoid_print
  print('[probe] permissions: notif=${perm.notificationsGranted} '
      'exact=${perm.exactAlarmGranted} battery=${perm.batteryOptimizationIgnored}');

  final r1 = await ReminderService.schedule(when: relWhen, content: '探针：相对时间提醒（70秒）');
  final r2 = await ReminderService.schedule(when: absWhen, content: '探针：绝对时间提醒');
  // ignore: avoid_print
  print('[probe] scheduled rel=$relWhen (exact=$r1), abs=$absWhen (exact=$r2)');

  // 订阅应用内提醒通道，验证进程内 Timer 到点是否触发（不依赖系统通知）。
  ReminderService.dueRemindersInApp.listen((content) {
    // ignore: avoid_print
    print('[probe] in-app reminder fired: $content at ${DateTime.now()}');
  });

  runApp(const MaterialApp(
    home: Scaffold(body: Center(child: Text('Reminder probe running'))),
  ));
}
