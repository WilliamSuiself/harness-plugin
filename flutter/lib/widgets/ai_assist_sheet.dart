import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../ai/ai_exceptions.dart';
import '../ai/ai_service.dart';
import '../storage/app_prefs.dart';

/// AI Assist 底部弹出面板。
///
/// 用法：
/// ```dart
/// final result = await showModalBottomSheet<AiAssistResult>(
///   context: context,
///   isScrollControlled: true,
///   builder: (_) => AiAssistSheet(
///     initialPrompt: '...',   // 可选，从暗语带过来
///     contextNote: '...',     // 可选，当前笔记内容
///   ),
/// );
/// if (result != null) {
///   // 处理 result.text + result.action
/// }
/// ```
class AiAssistSheet extends StatefulWidget {
  final String initialPrompt;
  final String? contextNote;
  const AiAssistSheet({
    super.key,
    this.initialPrompt = '',
    this.contextNote,
  });

  @override
  State<AiAssistSheet> createState() => _AiAssistSheetState();
}

class _AiAssistSheetState extends State<AiAssistSheet> {
  late TextEditingController _promptCtrl;
  final _outputCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _promptCtrl = TextEditingController(text: widget.initialPrompt);
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _outputCtrl.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final prompt = _promptCtrl.text.trim();
    if (prompt.isEmpty) {
      setState(() => _error = '请输入要 AI 帮你做啥');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _outputCtrl.text = '';
    });
    try {
      final svc = context.read<AiService>();
      final resp = await svc.complete(
        userPrompt: prompt,
        contextNote: widget.contextNote,
      );
      if (!mounted) return;
      setState(() {
        _outputCtrl.text = resp.content;
        _busy = false;
      });
    } on MissingApiKeyException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    } on AiHttpException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    } on AiNetworkException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    } on AiInvalidResponseException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '未知错误：$e';
        _busy = false;
      });
    }
  }

  void _emit(AiAssistAction action) {
    final text = _outputCtrl.text;
    if (text.trim().isEmpty) {
      setState(() => _error = '还没有生成内容');
      return;
    }
    Navigator.of(context).pop(AiAssistResult(text: text, action: action));
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<AppPrefs>();
    final providerName = prefs.aiProvider.displayName;
    final model = prefs.aiModel?.isNotEmpty == true ? prefs.aiModel : '(默认)';
    final mediaInsets = MediaQuery.of(context).viewInsets;

    return Padding(
      padding: EdgeInsets.only(bottom: mediaInsets.bottom),
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部：标题 + provider 标签 + 关闭
              Row(
                children: [
                  const Icon(Icons.auto_awesome, color: Colors.deepPurple),
                  const SizedBox(width: 8),
                  const Text('AI 辅助', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(providerName,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onPrimaryContainer,
                        )),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: '关闭',
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text('model: $model',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  )),
              const SizedBox(height: 12),
              // Prompt 输入
              TextField(
                controller: _promptCtrl,
                enabled: !_busy,
                maxLines: 3,
                minLines: 2,
                decoration: InputDecoration(
                  labelText: '想 AI 帮你做啥？',
                  hintText: '例：润色一下 / 帮我扩写 / 总结要点',
                  helperText: '试试说"狗狗"激活宠物助手',
                  helperMaxLines: 2,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (_busy) const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.send),
                      onPressed: _busy ? null : _generate,
                      label: const Text('生成'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // 输出区
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: _error != null
                        ? Text(_error!,
                            style: TextStyle(color: Theme.of(context).colorScheme.error))
                        : Text(
                            _outputCtrl.text.isEmpty
                                ? '（输出会显示在这里）'
                                : _outputCtrl.text,
                            style: const TextStyle(fontSize: 14, height: 1.5),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // 操作按钮
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.copy),
                      label: const Text('复制'),
                      onPressed: _busy ? null : () => _emit(AiAssistAction.copy),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.add_comment),
                      label: const Text('插入光标'),
                      onPressed: _busy ? null : () => _emit(AiAssistAction.insert),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.find_replace),
                      label: const Text('替换全文'),
                      onPressed: _busy ? null : () => _emit(AiAssistAction.replace),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// AI Assist 面板返回结果。
class AiAssistResult {
  final String text;
  final AiAssistAction action;
  const AiAssistResult({required this.text, required this.action});
}

enum AiAssistAction { copy, insert, replace }
