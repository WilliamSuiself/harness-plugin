import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/entry.dart';
import '../session/vault_session.dart';
import '../widgets/notes_list.dart';
import 'note_detail_screen.dart';

/// "分类" 底栏屏（替代原"知识库"）。
///
/// 内容仍是笔记，但用顶部 [ChoiceChip] 横向排列的过滤条按 [EntryKind] 过滤：
///   全部 / 笔记 / 凭证 / 资料 / 工作
///
/// 用 ChoiceChip 而不是 TabBarView + IndexedStack，因为后者的 InkWell
/// 在某些 Android 设备 + Material 3 组合下收不到点击事件。
class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key});

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  /// null 表示"全部"
  EntryKind? _selectedKind;

  static const _kinds = <EntryKind?>[
    null,
    EntryKind.note,
    EntryKind.credential,
    EntryKind.profile,
    EntryKind.work,
  ];

  String _label(EntryKind? k) => k == null ? '全部' : k.displayName;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<VaultSession>();
    final filtered = _selectedKind == null
        ? session.entries
        : session.entries.where((e) => e.kind == _selectedKind).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '分类',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        centerTitle: false,
        titleSpacing: 20,
        toolbarHeight: 56,
      ),
      body: Column(
        children: [
          // 过滤 chip 行（横滑）
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: [
                for (final k in _kinds) ...[
                  ChoiceChip(
                    label: Text(_label(k)),
                    selected: _selectedKind == k,
                    onSelected: (_) => setState(() => _selectedKind = k),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          // 笔记列表
          Expanded(
            child: filtered.isEmpty
                ? const NotesEmptyState()
                : _NotesFlatList(
                    entries: filtered,
                    onTapEntry: _openDetail,
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openDetail(String id) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => NoteDetailScreen(entryId: id)),
    );
    if (mounted) setState(() {});
  }
}

/// 扁平列表（无 nested scroll），按日期分组渲染 header + NoteRow。
class _NotesFlatList extends StatelessWidget {
  final List<Entry> entries;
  final void Function(String id) onTapEntry;
  const _NotesFlatList({required this.entries, required this.onTapEntry});

  @override
  Widget build(BuildContext context) {
    final groups = NotesList.groupByDate(entries);
    // 把分组展平成 [header|entry|entry|header|...] 列表
    final flat = <Object>[];
    for (final g in groups.entries) {
      if (g.value.isEmpty) continue;
      flat.add(_HeaderItem(g.key));
      for (final e in g.value) {
        flat.add(_EntryItem(e));
      }
    }
    return ListView.builder(
      itemCount: flat.length,
      itemBuilder: (ctx, i) {
        final item = flat[i];
        if (item is _HeaderItem) {
          return SectionHeader(title: item.title);
        }
        if (item is _EntryItem) {
          return NoteRow(entry: item.entry, onTap: () => onTapEntry(item.entry.id));
        }
        return const SizedBox.shrink();
      },
    );
  }
}

class _HeaderItem {
  final String title;
  _HeaderItem(this.title);
}

class _EntryItem {
  final Entry entry;
  _EntryItem(this.entry);
}
