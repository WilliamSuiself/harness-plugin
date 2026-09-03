import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../companion/screens/companion_home_screen.dart';
import '../storage/app_prefs.dart';
import 'category_screen.dart';
import 'editor_screen.dart';
import 'me_screen.dart';
import 'notes_screen.dart';
import 'pet_screen.dart';

/// 根级导航：4 个底栏屏（"暗语" / 知识库 / 笔记 / 我）。
///
/// 设计参考：iOS Large Title + 扁平列表 + 底栏 active pill 高亮。
///
/// 第一个底栏的名字取自 [AppPrefs.aiCodewords.first]（默认 "狗狗"），
/// 用户在 Settings → AI 辅助里改暗语，底栏名会跟着变。
class RootScreen extends StatefulWidget {
  final Widget Function(BuildContext, String assetPath)? petFrameBuilder;
  const RootScreen({super.key, this.petFrameBuilder});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  int _index = 2; // 默认进"笔记"屏（和 ima 截图一致）

  // 各 tab 的 push 路由
  void _openEditor(String entryId) {
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => EditorScreen(
            entryId: entryId,
            onBack: () => Navigator.of(context).pop(),
          ),
        ))
        .then((_) {
      if (mounted) setState(() {}); // 让 IndexedStack 里相应屏 rebuild
    });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<AppPrefs>();
    final petName = prefs.aiCodewords.isNotEmpty ? prefs.aiCodewords.first : '宠物';

    final tabs = <_TabSpec>[
      _TabSpec(
        label: petName,
        icon: Icons.pets_outlined,
        activeIcon: Icons.pets,
        screen: PetScreen(petFrameBuilder: widget.petFrameBuilder),
      ),
      _TabSpec(
        label: '分类',
        icon: Icons.account_tree_outlined,
        activeIcon: Icons.account_tree,
        screen: const CategoryScreen(),
      ),
      _TabSpec(
        label: '笔记',
        icon: Icons.notes_outlined,
        activeIcon: Icons.notes,
        screen: NotesScreen(
          onAdd: () => _openEditor('new'),
          onEdit: (id) => _openEditor(id),
        ),
      ),
      _TabSpec(
        // 底栏其它标签都是 2 字（"分类"/"笔记"）或 1 字（"我"），5 个 tab
        // 挤在一起时用"记忆宠物"4 字会把 Row 撑溢出，改用 2 字。
        // 叫"陪伴"而不是"宠物"，是为了跟第一个 tab（暗语/浮动宠物动画，
        // 默认标签是用户自定义的暗语比如"狗狗"）区分开，避免两个 tab
        // 看起来都叫"宠物"造成混淆。
        label: '陪伴',
        icon: Icons.favorite_outline,
        activeIcon: Icons.favorite,
        screen: const CompanionHomeScreen(),
      ),
      _TabSpec(
        label: '我',
        icon: Icons.person_outline,
        activeIcon: Icons.person,
        screen: const MeScreen(),
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: tabs.map((t) => t.screen).toList(),
      ),
      bottomNavigationBar: _PetBottomNav(
        currentIndex: _index,
        tabs: tabs,
        onTap: (i) => setState(() => _index = i),
      ),
    );
  }
}

class _TabSpec {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final Widget screen;
  _TabSpec({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.screen,
  });
}

/// 4 tab 底栏，仿 ima 风格：
///   - active tab 是黑底白字 + 实心 icon
///   - inactive 是透明 + outline icon + 主色文字
///   - 整条 bar 顶部一条极细分割线
class _PetBottomNav extends StatelessWidget {
  final int currentIndex;
  final List<_TabSpec> tabs;
  final ValueChanged<int> onTap;

  const _PetBottomNav({
    required this.currentIndex,
    required this.tabs,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
            width: 0.5,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: _NavItem(
                    spec: tabs[i],
                    selected: i == currentIndex,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final _TabSpec spec;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({
    required this.spec,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = selected ? scheme.onSurface : Colors.transparent;
    final fg = selected ? scheme.surface : scheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? spec.activeIcon : spec.icon,
                size: 16,
                color: fg,
              ),
              const SizedBox(width: 4),
              Text(
                spec.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
