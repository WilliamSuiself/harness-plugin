// 提醒意图解析器的单元测试：固定 now，覆盖相对时间（阿拉伯/中文数字）、
// 绝对时间（带/不带"今天/明天"前缀、中文报时、"半"）、以及非法输入。
// 这些用例对应真机上 ASR 实测会遇到的口语变体。

import 'package:flutter_test/flutter_test.dart';
import 'package:memorypets/companion/skills/reminder_intent.dart';

void main() {
  // 固定一个"上午"时刻做 now，避免"过了点顺延明天"的分支干扰断言。
  final morning = DateTime(2026, 9, 4, 8, 0);
  // 固定一个"晚上"时刻，用于测"今天的点已过 -> 顺延明天"。
  final evening = DateTime(2026, 9, 4, 20, 0);

  group('相对时间', () {
    test('阿拉伯数字分钟', () {
      final hit = ReminderIntentDetector.detect('提醒我10分钟后喝水', now: morning)!;
      expect(hit.when, morning.add(const Duration(minutes: 10)));
      expect(hit.content, '喝水');
    });

    test('中文数字分钟（ASR 丢"我"字场景）', () {
      final hit = ReminderIntentDetector.detect('提醒一分钟后喝水', now: morning)!;
      expect(hit.when, morning.add(const Duration(minutes: 1)));
    });

    test('"两"表示 2', () {
      final hit = ReminderIntentDetector.detect('提醒我两分钟后吃药', now: morning)!;
      expect(hit.when, morning.add(const Duration(minutes: 2)));
      expect(hit.content, '吃药');
    });

    test('阿拉伯数字小时', () {
      final hit = ReminderIntentDetector.detect('提醒我2小时后休息', now: morning)!;
      expect(hit.when, morning.add(const Duration(hours: 2)));
    });

    test('十几的中文数字分钟', () {
      final hit = ReminderIntentDetector.detect('提醒我十五分钟后看消息', now: morning)!;
      expect(hit.when, morning.add(const Duration(minutes: 15)));
    });

    test('几十的中文数字小时', () {
      final hit = ReminderIntentDetector.detect('提醒我二十小时后睡觉', now: morning)!;
      expect(hit.when, morning.add(const Duration(hours: 20)));
    });
  });

  group('绝对时间', () {
    test('明天 + 阿拉伯时分', () {
      final hit = ReminderIntentDetector.detect('提醒我明天9:00开会', now: morning)!;
      expect(hit.when, DateTime(2026, 9, 5, 9, 0));
      expect(hit.content, '开会');
    });

    test('省略前缀 + 还没到点 -> 今天', () {
      final hit = ReminderIntentDetector.detect('提醒我9点开会', now: morning)!;
      expect(hit.when, DateTime(2026, 9, 4, 9, 0));
    });

    test('省略前缀 + 已过点 -> 顺延明天', () {
      final hit = ReminderIntentDetector.detect('提醒我9点开会', now: evening)!;
      expect(hit.when, DateTime(2026, 9, 5, 9, 0));
    });

    test('中文报时"九点五十二"', () {
      final hit = ReminderIntentDetector.detect('提醒我九点五十二上洗手间', now: morning)!;
      expect(hit.when, DateTime(2026, 9, 4, 9, 52));
      expect(hit.content, '上洗手间');
    });

    test('中文报时"十点零五分"（带"分"字）', () {
      final hit = ReminderIntentDetector.detect('提醒我十点零五分吃饭', now: morning)!;
      expect(hit.when, DateTime(2026, 9, 4, 10, 5));
      expect(hit.content, '吃饭');
    });

    test('"半"表示 30 分', () {
      final hit = ReminderIntentDetector.detect('提醒我十二点半睡觉', now: morning)!;
      expect(hit.when, DateTime(2026, 9, 4, 12, 30));
      expect(hit.content, '睡觉');
    });

    test('时间前置语序"一小时后提醒我"', () {
      final hit = ReminderIntentDetector.detect('一小时后提醒我吃饭', now: morning)!;
      expect(hit.when, morning.add(const Duration(hours: 1)));
      expect(hit.content, '吃饭');
    });

    test('时间前置语序"10分钟后提醒我"', () {
      final hit = ReminderIntentDetector.detect('10分钟后提醒我喝水', now: morning)!;
      expect(hit.when, morning.add(const Duration(minutes: 10)));
      expect(hit.content, '喝水');
    });

    test('晚上时间"二十点十五分"', () {
      final hit = ReminderIntentDetector.detect('提醒我明天二十点十五分锻炼', now: morning)!;
      expect(hit.when, DateTime(2026, 9, 5, 20, 15));
    });

    test('"点钟"后缀不混入内容', () {
      final hit = ReminderIntentDetector.detect('提醒我十点钟去吃饭', now: morning)!;
      expect(hit.when, DateTime(2026, 9, 4, 10, 0));
      expect(hit.content, '去吃饭');
    });
  });

  group('非法/不应误触发的输入', () {
    test('不是报时间的句子', () {
      expect(ReminderIntentDetector.detect('提醒我3件事要做', now: morning), isNull);
    });

    test('非法小时', () {
      expect(ReminderIntentDetector.detect('提醒我25点睡觉', now: morning), isNull);
    });

    test('只有触发词没有时间', () {
      expect(ReminderIntentDetector.detect('提醒我', now: morning), isNull);
    });

    test('跟提醒无关的普通聊天', () {
      expect(ReminderIntentDetector.detect('今天天气怎么样', now: morning), isNull);
    });
  });
}
