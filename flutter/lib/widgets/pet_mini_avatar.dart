import 'package:flutter/material.dart';

/// 小尺寸宠物循环动画头像——复用"暗语"页大 banner 用的同一套
/// `assets/standing/NN.png` 帧序列，缩小成按钮大小。
///
/// 用在陪伴页的发送键：单击发送文字，长按切到语音模式（两个手势都挂在
/// 外层同一个 GestureDetector 上，这个 widget 只管"好不好看/像不像在
/// 呼吸"，不处理手势）。[active] 为 true 时（正在录音）会加一个红色描边
/// 提示用户"现在是在听你说话"。
class PetMiniAvatar extends StatefulWidget {
  final double size;
  final bool active;
  const PetMiniAvatar({super.key, this.size = 44, this.active = false});

  @override
  State<PetMiniAvatar> createState() => _PetMiniAvatarState();
}

class _PetMiniAvatarState extends State<PetMiniAvatar> with SingleTickerProviderStateMixin {
  // 跟 pet_screen.dart 的 PetMood.standing 帧列表保持一致。
  static const _frames = [
    '02', '03', '04', '05', '06', '07', '08', '09', '10', '11',
    '12', '13', '14', '15', '16', '17', '18', '19', '20',
  ];

  late final AnimationController _ctrl;
  int _frame = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 4))
      ..addListener(_onTick)
      ..repeat();
  }

  void _onTick() {
    final f = (_ctrl.value * _frames.length).floor() % _frames.length;
    if (f != _frame) setState(() => _frame = f);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final path = 'assets/standing/${_frames[_frame]}.png';
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.active
            ? Colors.redAccent.withValues(alpha: 0.15)
            : scheme.primaryContainer,
        border: widget.active ? Border.all(color: Colors.redAccent, width: 2) : null,
      ),
      padding: const EdgeInsets.all(4),
      child: ClipOval(
        child: Image.asset(
          path,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          cacheWidth: (widget.size * 2).round(),
          cacheHeight: (widget.size * 2).round(),
          errorBuilder: (ctx, err, st) => Icon(Icons.pets, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
