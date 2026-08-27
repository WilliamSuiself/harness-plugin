import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../storage/app_prefs.dart';
import '../widgets/ai_assist_sheet.dart';
import 'pet_banner.dart';

/// 宠物屏（底栏第 1 个，名字 = 用户暗语，默认"狗狗"）。
///
/// 顶层 iOS Large Title 模式：title 用 [AppPrefs.aiCodewords.first]，
/// 用户在 Settings 里改暗语，标题和底栏名都跟着变。
///
/// 内容：
///   1. 宠物 banner（mood 切换 + 当前心情文案 + 帧动画）
///   2. AI 辅助入口（打开 [AiAssistSheet] 让用户跟宠物聊天/写作）
///   3. 一些快捷动作（先放占位卡片）
class PetScreen extends StatefulWidget {
  /// 用于注入自定义的宠物帧渲染 widget（widget test 绕过真实 Image.asset）。
  final Widget Function(BuildContext, String assetPath)? petFrameBuilder;
  const PetScreen({super.key, this.petFrameBuilder});

  @override
  State<PetScreen> createState() => _PetScreenState();
}

class _PetScreenState extends State<PetScreen> with SingleTickerProviderStateMixin {
  PetMood _mood = PetMood.standing;
  int _petFrame = 0;
  late final AnimationController _petAnim;

  // 各心情对应的帧序列（与 pet_banner.dart 保持一致）
  static const Map<PetMood, List<String>> _frames = {
    PetMood.standing: [
      '02','03','04','05','06','07','08','09','10','11',
      '12','13','14','15','16','17','18','19','20',
    ],
    PetMood.thinking: [
      '01','02','03','04','05','06','07','08','09','10',
      '11','12','13','14','15','16','17','18','19','20',
    ],
    PetMood.waiting: [
      '04','05','06','07','08','09','10','11','12','13',
      '14','15','16','17','18','19','20',
    ],
    PetMood.sleeping: [
      '03','04','05','06','07','08','09','10','11','12',
      '13','14','15','16','17','18','19','20',
    ],
  };

  static const Map<PetMood, String> _captions = {
    PetMood.standing: '今天也要好好记下身边的小事 🐾',
    PetMood.thinking: '我正在想事情… ✨',
    PetMood.waiting: '等你下指令～ ⏳',
    PetMood.sleeping: '（嘘，正在打盹…）💤',
  };

  bool _precached = false;

  @override
  void initState() {
    super.initState();
    _petAnim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )
      ..addListener(_onPetTick)
      ..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // precacheImage() 依赖 MediaQuery（通过 InheritedWidget），在 initState()
    // 里调用会在 widget 挂上 element tree 之前触发 "dependOnInheritedWidgetOfExactType
    // called before initState() completed" 断言。didChangeDependencies() 是
    // inherited widget 已经可用、且安全发起这类依赖调用的第一个时机。
    if (!_precached) {
      _precached = true;
      _precacheAllFrames();
    }
  }

  @override
  void dispose() {
    _petAnim.dispose();
    super.dispose();
  }

  void _onPetTick() {
    final list = _frames[_mood]!;
    setState(() {
      _petFrame = (_petAnim.value * list.length).floor() % list.length;
    });
  }

  Future<void> _precacheAllFrames() async {
    final futures = <Future<void>>[];
    for (final mood in PetMood.values) {
      for (final f in _frames[mood]!) {
        futures.add(precacheImage(AssetImage('assets/${mood.name}/$f.png'), context));
      }
    }
    await Future.wait(futures);
  }

  String _currentPetAssetPath() {
    final list = _frames[_mood]!;
    final frame = list[_petFrame % list.length];
    return 'assets/${_mood.name}/$frame.png';
  }

  void _setMood(PetMood mood) {
    if (_mood == mood) return;
    setState(() {
      _mood = mood;
      _petFrame = 0;
      _petAnim.value = 0;
    });
  }

  Future<void> _openAiAssist() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AiAssistSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<AppPrefs>();
    final petName = prefs.aiCodewords.isNotEmpty ? prefs.aiCodewords.first : '宠物';

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: Text(petName),
            pinned: true,
            actions: [
              IconButton(
                icon: const Icon(Icons.tune),
                tooltip: '切换心情',
                onPressed: _showMoodPicker,
              ),
            ],
          ),
          // 宠物 banner
          SliverToBoxAdapter(
            child: PetBanner(
              assetPath: _currentPetAssetPath(),
              mood: _mood,
              petFrameBuilder: widget.petFrameBuilder,
            ),
          ),
          // 当前心情文案 + AI 入口
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Text(
                _captions[_mood]!,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          // AI 辅助大按钮
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            sliver: SliverToBoxAdapter(
              child: _ActionCard(
                icon: Icons.auto_awesome,
                title: 'AI 辅助',
                subtitle: '点我跟"$petName"聊、扩写、润色、总结',
                onTap: _openAiAssist,
              ),
            ),
          ),
          // 占位：以后接历史对话 / 收藏 / 习惯
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            sliver: SliverToBoxAdapter(
              child: _ActionCard(
                icon: Icons.history,
                title: '最近对话',
                subtitle: '敬请期待',
                enabled: false,
                onTap: () {},
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            sliver: SliverToBoxAdapter(
              child: _ActionCard(
                icon: Icons.bookmark_outline,
                title: '收藏的笔记',
                subtitle: '去"笔记"里给重要条目加星标（敬请期待）',
                enabled: false,
                onTap: () {},
              ),
            ),
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
        ],
      ),
    );
  }

  void _showMoodPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: PetMood.values.map((m) {
              return ListTile(
                leading: Icon(
                  m == _mood ? Icons.check_circle : Icons.circle_outlined,
                  color: m == _mood
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                title: Text(_moodLabel(m)),
                onTap: () {
                  _setMood(m);
                  Navigator.pop(ctx);
                },
              );
            }).toList(),
          ),
        );
      },
    );
  }

  String _moodLabel(PetMood m) {
    switch (m) {
      case PetMood.standing:
        return '待机';
      case PetMood.thinking:
        return '思考';
      case PetMood.waiting:
        return '等待指令';
      case PetMood.sleeping:
        return '打盹';
    }
  }
}

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: enabled
                            ? Theme.of(context).colorScheme.onSurface
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
