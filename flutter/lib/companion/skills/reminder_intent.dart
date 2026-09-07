/// 极简"提醒"意图检测：跟 memory_intent.dart 同一个思路（关键词触发 +
/// 正则抽取），不走 LLM function calling（那是阶段2/3的工作）。
///
/// v1 支持两种时间表达：
///   - 相对时间："提醒我 10分钟后 交房租" / "提醒我 2小时后 喝水"
///   - 明天/今天固定时刻："提醒我 明天 9:00 开会" / "提醒我 今天 18:30 取快递"
/// 其它更自然的表达（"下周三"、"半小时后"里的"半"、"后天"……）v1 都不支持，
/// 识别不出时间就返回 null，交给上层提示用户换个说法。
///
/// 容错点（踩坑记录：语音输入实测"提醒我10分钟后喝水"被 ASR 识别成
/// "提醒一分钟后喝水"——丢了"我"字，"10"被听成中文数字"一"）：
///   - 触发词允许省略"我"（"提醒" 后面不强制要求紧跟"我"）
///   - 数量支持中文数字一到十（一/两/三/四/五/六/七/八/九/十），不只是阿拉伯数字
class ReminderIntentHit {
  final DateTime when;
  final String content;
  const ReminderIntentHit({required this.when, required this.content});
}

class ReminderIntentDetector {
  // 触发词故意做成"提醒"+可选的"我/一下/我一下"，覆盖 ASR 常见丢字场景。
  static final _triggerPattern = RegExp(r'^(提醒|帮我提醒|设置提醒)(我|一下|我一下)?');

  static const _chineseDigits = {
    '一': 1, '两': 2, '二': 2, '三': 3, '四': 4, '五': 5,
    '六': 6, '七': 7, '八': 8, '九': 9, '十': 10,
  };

  /// 把"10"或"一"/"十五"/"二十"这类阿拉伯数字/中文数字解析成 int；
  /// 都解析不出来返回 null。单位是"小时"时单独处理"半"（"半小时"=30 分钟），
  /// 其它情况交给 _parseHourOrMinute（支持到 59，够日常提醒用）。
  static int? _parseAmount(String s) {
    final n = int.tryParse(s);
    if (n != null) return n;
    return _chineseDigits[s] ?? _parseHourOrMinute(s);
  }

  static const _chineseUnitDigits = {
    '零': 0, '〇': 0, '一': 1, '二': 2, '两': 2, '三': 3, '四': 4,
    '五': 5, '六': 6, '七': 7, '八': 8, '九': 9, '半': 30,
  };

  /// 解析 0-59 范围的"小时/分钟"数值：阿拉伯数字直接 parse；中文数字支持
  /// "十"(10) / "十几"(11-19) / "几十"(20/30/40/50) / "几十几"(21-59)，
  /// 以及"半"(30)。识别不出来返回 null。
  static int? _parseHourOrMinute(String s) {
    final direct = int.tryParse(s);
    if (direct != null) return direct;
    if (s.isEmpty) return null;
    if (s == '十') return 10;
    if (s == '半') return 30;
    if (s.length == 1) return _chineseUnitDigits[s];
    if (s.contains('十')) {
      final parts = s.split('十');
      final tensChar = parts[0];
      final onesChar = parts.length > 1 ? parts[1] : '';
      final tens = tensChar.isEmpty ? 1 : (_chineseUnitDigits[tensChar] ?? 0);
      final ones = onesChar.isEmpty ? 0 : (_chineseUnitDigits[onesChar] ?? 0);
      return tens * 10 + ones;
    }
    // 没有"十"的多字符表达（"零五"、"二五"）：逐位拼接，十位在前。
    if (s.length >= 2) {
      var value = 0;
      for (final ch in s.split('')) {
        final d = _chineseUnitDigits[ch];
        if (d == null) return null;
        value = value * 10 + d;
      }
      return value;
    }
    return null;
  }

  static ReminderIntentHit? detect(String text, {DateTime? now}) {
    final trimmed = text.trim();

    // 时间前置语序："一小时后提醒我吃饭" / "10分钟后提醒我喝水" /
    // "半小时后提醒我锻炼"。触发词在中间，相对时间在前——单独处理。
    // 注意这里同样要触发词出现（"提醒"/"叫我"），避免把"一小时后吃饭"
    // 这种只是陈述的句子误吞。
    final midMatch = RegExp(
      r'^([\d一两二三四五六七八九十半]+)\s*(分钟|小时)\s*后\s*[，,]?\s*(提醒我|叫我|提醒)\s*[，,：:]?\s*(.+)$',
    ).firstMatch(trimmed);
    if (midMatch != null) {
      final amountStr = midMatch.group(1)!;
      final amount = _parseAmount(amountStr);
      final unit = midMatch.group(2)!;
      final content = midMatch.group(4)!.trim();
      if (amount == null || content.isEmpty) return null;
      final n0 = now ?? DateTime.now();
      final when = unit == '分钟' || (unit == '小时' && amountStr == '半')
          ? n0.add(Duration(minutes: amount))
          : n0.add(Duration(hours: amount));
      return ReminderIntentHit(when: when, content: content);
    }

    final triggerMatch = _triggerPattern.firstMatch(trimmed);
    if (triggerMatch == null) return null;
    final rest = trimmed.substring(triggerMatch.end).trim();
    if (rest.isEmpty) return null;

    final n = now ?? DateTime.now();

    // 相对时间："10分钟后 XXX" / "一分钟后 XXX" / "2小时后 XXX" / "半小时后 XXX"
    final relMatch =
        RegExp(r'^([\d一两二三四五六七八九十半]+)\s*(分钟|小时)\s*后\s*[，,：:]?\s*(.+)$').firstMatch(rest);
    if (relMatch != null) {
      final amountStr = relMatch.group(1)!;
      final amount = _parseAmount(amountStr);
      final unit = relMatch.group(2)!;
      final content = relMatch.group(3)!.trim();
      if (amount == null || content.isEmpty) return null;
      // "半小时"口语里就是 30 分钟，不是 30 小时——单独处理这个特例。
      final when = unit == '分钟' || (unit == '小时' && amountStr == '半')
          ? n.add(Duration(minutes: amount))
          : n.add(Duration(hours: amount));
      return ReminderIntentHit(when: when, content: content);
    }

    // 绝对时间："今天/明天 9:00 XXX"、"9点 XXX"（不说"今天"默认当天，过了点
    // 自动顺延明天）、"九点五十二 XXX"（纯中文数字报时，无单位分隔）。
    // 小时/分钟部分统一用 _parseHourOrMinute 解析，兼容阿拉伯数字和中文数字。
    // 注意：[点:：] 不做成可选——如果允许没有任何时间标记就把开头数字当成
    // 小时，"提醒我3件事要做"这种压根不是在报时间的句子也会被误吞。
    final absMatch = RegExp(
      r'^(今天|明天)?\s*([\d零〇一二两三四五六七八九十]{1,3})[点:：]([\d零〇一二两三四五六七八九十半]{0,3})[分钟]?\s*[，,：:]?\s*(.+)$',
    ).firstMatch(rest);
    if (absMatch != null) {
      final dayOffset = absMatch.group(1) == '明天' ? 1 : 0;
      final hour = _parseHourOrMinute(absMatch.group(2)!);
      final minuteStr = absMatch.group(3)!;
      final minute = minuteStr.isEmpty ? 0 : _parseHourOrMinute(minuteStr);
      final content = absMatch.group(4)!.trim();
      if (hour == null || minute == null || content.isEmpty || hour > 23 || minute > 59) {
        return null;
      }
      var when = DateTime(n.year, n.month, n.day, hour, minute).add(Duration(days: dayOffset));
      // 没说"今天/明天"、或者说了"今天"但这个点已经过了：顺延到明天，
      // 避免设置一个"过去"的提醒。
      if (dayOffset == 0 && when.isBefore(n)) {
        when = when.add(const Duration(days: 1));
      }
      return ReminderIntentHit(when: when, content: content);
    }

    return null;
  }
}
