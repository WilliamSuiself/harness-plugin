import 'package:flutter/material.dart';

/// 陪伴模块场景化"宠物反应"帧动画——跟 widgets/pet_mini_avatar.dart 同一个
/// 循环播放实现思路，抽成通用组件复用，因为这里要接好几套不同素材：
///
///   - notified     ：西装宠物拿着手机开心大笑（到点提醒弹窗，"到时间啦"）
///   - reminder_set  ：同一场景的另一条素材（提醒"设置成功"时的确认反馈，
///                     跟 notified 是不同触发时机，故意用视觉相近但不同的
///                     两份素材区分"设置"和"触发"这两个瞬间）
///   - checking      ：宠物盯着手机等消息（等 LLM 回复时的"忙"指示）
///   - noting        ：宠物拿着笔记本写字（记忆管理页——"记事"主题）
///   - reading       ：宠物翻着书看（审计日志页——"回顾"主题）
///
/// 每套素材帧数不同（10~20 张不等），调用方按 [PetReactionFrames] 里登记
/// 好的帧数走，不需要自己数文件。
class PetReactionFrames {
  static const notified = 20;
  static const reminderSet = 20;
  static const checking = 13;
  static const noting = 17;
  static const reading = 10;
}

class PetReaction extends StatefulWidget {
  final String folder;
  final int frameCount;
  final double size;
  final Duration duration;
  final BoxFit fit;

  const PetReaction({
    super.key,
    required this.folder,
    required this.frameCount,
    this.size = 96,
    this.duration = const Duration(seconds: 3),
    this.fit = BoxFit.contain,
  });

  @override
  State<PetReaction> createState() => _PetReactionState();
}

class _PetReactionState extends State<PetReaction> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  int _frame = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration)
      ..addListener(_onTick)
      ..repeat();
  }

  void _onTick() {
    final f = (_ctrl.value * widget.frameCount).floor() % widget.frameCount;
    if (f != _frame) setState(() => _frame = f);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 素材文件从 01.png 起（不是 pet_mini_avatar.dart 那套从 02 起的
    // standing 帧），两位数补零。
    final frame = (_frame + 1).toString().padLeft(2, '0');
    final path = 'assets/${widget.folder}/$frame.png';
    return Image.asset(
      path,
      width: widget.size,
      height: widget.size,
      fit: widget.fit,
      gaplessPlayback: true,
      cacheWidth: (widget.size * 2).round(),
      cacheHeight: (widget.size * 2).round(),
      errorBuilder: (ctx, err, st) => Icon(
        Icons.pets,
        size: widget.size * 0.6,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}
