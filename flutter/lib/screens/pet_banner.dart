import 'package:flutter/material.dart';

/// 宠物状态：决定动画用哪一组帧（`assets/{mood}/`）。
enum PetMood { standing, thinking, waiting, sleeping }

/// 顶部宠物 banner。背景色 + 宠物帧动画。
///
/// 闪烁修复版：
///   - 不再使用 `frameBuilder + AnimatedOpacity`（那会让每帧淡入 80ms 闪 1 秒）
///   - 用 `gaplessPlayback: true` + `cacheWidth/Height` 限制解码尺寸
///   - StatefulWidget 在 initState 里 precache 当前帧
class PetBanner extends StatefulWidget {
  final String assetPath;
  final PetMood mood;
  final Widget Function(BuildContext, String assetPath)? petFrameBuilder;

  const PetBanner({
    super.key,
    required this.assetPath,
    required this.mood,
    this.petFrameBuilder,
  });

  @override
  State<PetBanner> createState() => _PetBannerState();
}

class _PetBannerState extends State<PetBanner> {
  String? _displayedPath;

  @override
  void initState() {
    super.initState();
    _displayedPath = widget.assetPath;
    _precacheCurrent();
  }

  @override
  void didUpdateWidget(covariant PetBanner old) {
    super.didUpdateWidget(old);
    if (old.assetPath != widget.assetPath) {
      setState(() => _displayedPath = widget.assetPath);
    }
  }

  Future<void> _precacheCurrent() async {
    try {
      await precacheImage(AssetImage(widget.assetPath), context);
    } catch (_) {
      // ignore; Image.asset 自身会 retry
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = switch (widget.mood) {
      PetMood.thinking => scheme.tertiaryContainer,
      PetMood.waiting => scheme.secondaryContainer,
      PetMood.sleeping => scheme.surfaceContainerHigh,
      PetMood.standing => scheme.primaryContainer,
    };
    return Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Center(
        child: SizedBox(
          width: 120,
          height: 120,
          child: widget.petFrameBuilder != null
              ? widget.petFrameBuilder!(context, widget.assetPath)
              : Image.asset(
                  _displayedPath ?? widget.assetPath,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  cacheWidth: 192,
                  cacheHeight: 192,
                  errorBuilder: (ctx, err, st) => Container(
                    color: scheme.surfaceContainerHighest,
                    child: Icon(Icons.pets, color: scheme.onSurfaceVariant),
                  ),
                ),
        ),
      ),
    );
  }
}
