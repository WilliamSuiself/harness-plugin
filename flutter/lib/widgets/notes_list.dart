import 'package:flutter/material.dart';

import '../models/entry.dart';

/// 共享的笔记列表渲染（被 notes_screen / category_screen 共用）。
///
/// 提供：
///   - [dateGroupedEntries]：把 entries 按"今天/过去7天/过去30天/更早"分组
///   - [NoteRow]：扁平无卡片的笔记行
///   - [sectionHeader]：分组小标题
class NotesList {
  /// 把 entries 按更新时间分到 4 个 section。
  static const String sectionToday = '今天';
  static const String sectionThisWeek = '过去7天';
  static const String sectionThisMonth = '过去30天';
  static const String sectionOlder = '更早';

  static Map<String, List<Entry>> groupByDate(List<Entry> all) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final sevenDaysAgo = today.subtract(const Duration(days: 7));
    final thirtyDaysAgo = today.subtract(const Duration(days: 30));

    final todayList = <Entry>[];
    final weekList = <Entry>[];
    final monthList = <Entry>[];
    final olderList = <Entry>[];

    for (final e in all) {
      final ts = e.updatedAt > 0 ? e.updatedAt : e.createdAt;
      final d = DateTime.fromMillisecondsSinceEpoch(ts);
      if (_isSameDay(d, today)) {
        todayList.add(e);
      } else if (d.isAfter(sevenDaysAgo)) {
        weekList.add(e);
      } else if (d.isAfter(thirtyDaysAgo)) {
        monthList.add(e);
      } else {
        olderList.add(e);
      }
    }

    int byUpdatedDesc(Entry a, Entry b) {
      final ta = a.updatedAt > 0 ? a.updatedAt : a.createdAt;
      final tb = b.updatedAt > 0 ? b.updatedAt : b.createdAt;
      return tb.compareTo(ta);
    }

    todayList.sort(byUpdatedDesc);
    weekList.sort(byUpdatedDesc);
    monthList.sort(byUpdatedDesc);
    olderList.sort(byUpdatedDesc);

    return {
      sectionToday: todayList,
      sectionThisWeek: weekList,
      sectionThisMonth: monthList,
      sectionOlder: olderList,
    };
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

/// 笔记行：扁平、无卡片、左对齐。点 [onTap] 进入详情。
class NoteRow extends StatelessWidget {
  final Entry entry;
  final VoidCallback onTap;
  const NoteRow({super.key, required this.entry, required this.onTap});

  String _timeLabel(int ts) {
    if (ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final entryDay = DateTime(d.year, d.month, d.day);
    if (entryDay == today) {
      return '${_two(d.hour)}:${_two(d.minute)}';
    }
    if (now.difference(entryDay).inDays < 7) {
      const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
      return '星期${weekdays[d.weekday - 1]}';
    }
    if (entryDay.year == today.year) {
      return '${_two(d.month)}/${_two(d.day)}';
    }
    return '${d.year}/${_two(d.month)}/${_two(d.day)}';
  }

  String _two(int n) => n < 10 ? '0$n' : '$n';

  @override
  Widget build(BuildContext context) {
    final ts = entry.updatedAt > 0 ? entry.updatedAt : entry.createdAt;
    final time = _timeLabel(ts);
    final preview = entry.kind == EntryKind.credential
        ? (entry.hint ?? '••••••')
        : entry.value;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.label.isEmpty ? '（无标题）' : entry.label,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (time.isNotEmpty) ...[
                  Text(
                    time,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    preview,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 渲染一个分组的 section header（如"今天"、"过去7天"）。
class SectionHeader extends StatelessWidget {
  final String title;
  const SectionHeader({super.key, required this.title});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// 空态组件（列表为空时显示）
class NotesEmptyState extends StatelessWidget {
  const NotesEmptyState({super.key});
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.notes,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            '还没有笔记',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            '点右上角 + 新建一条',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
