import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/entry.dart';
import '../session/vault_session.dart';
import '../widgets/ai_assist_sheet.dart';

class EditorScreen extends StatefulWidget {
  final String entryId; // "new" 表示新建
  final VoidCallback onBack;

  const EditorScreen({super.key, required this.entryId, required this.onBack});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late EntryKind _kind;
  final _labelCtrl = TextEditingController();
  final _valueCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  final _dueCtrl = TextEditingController();
  final _hintCtrl = TextEditingController();
  bool _revealValue = false;
  bool _saving = false;

  bool get _isNew => widget.entryId == 'new';

  @override
  void initState() {
    super.initState();
    final session = context.read<VaultSession>();
    final existing = _isNew ? null : session.findById(widget.entryId);
    _kind = existing?.kind ?? EntryKind.note;
    _labelCtrl.text = existing?.label ?? '';
    _valueCtrl.text = existing?.value ?? '';
    _tagsCtrl.text = existing?.tags.join(', ') ?? '';
    _dueCtrl.text = existing?.dueDate ?? '';
    _hintCtrl.text = existing?.hint ?? '';
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _valueCtrl.dispose();
    _tagsCtrl.dispose();
    _dueCtrl.dispose();
    _hintCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_labelCtrl.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final session = context.read<VaultSession>();
    final now = DateTime.now().millisecondsSinceEpoch;
    final tags = _tagsCtrl.text
        .split(RegExp('[,，]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final existing = _isNew ? null : session.findById(widget.entryId);
    final entry = Entry(
      id: existing?.id ?? 'entry_${const Uuid().v4()}',
      kind: _kind,
      label: _labelCtrl.text.trim(),
      value: _valueCtrl.text,
      tags: tags,
      dueDate: _dueCtrl.text.trim().isEmpty ? null : _dueCtrl.text.trim(),
      hint: _hintCtrl.text.trim().isEmpty ? null : _hintCtrl.text.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await session.upsertEntry(entry);
    if (!mounted) return;
    setState(() => _saving = false);
    widget.onBack();
  }

  Future<void> _delete() async {
    final session = context.read<VaultSession>();
    await session.deleteEntry(widget.entryId);
    widget.onBack();
  }

  // ---------------------------------------------------------------------------
  // AI 辅助相关
  // ---------------------------------------------------------------------------

  /// 通过 AppBar 的 ✦ 按钮触发，弹出 AI Assist 面板。
  /// 暗语不在笔记正文里自动检测了——AI 输入框里有 system prompt 提示，
  /// 用户在 prompt 里提到暗语即可触发宠物人格。
  Future<void> _openAiAssist({String initialPrompt = ''}) async {
    final result = await showModalBottomSheet<AiAssistResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AiAssistSheet(
        initialPrompt: initialPrompt,
        contextNote: _valueCtrl.text,
      ),
    );
    if (result == null) return;
    if (!mounted) return;
    switch (result.action) {
      case AiAssistAction.copy:
        // 已经在 sheet 里 emit 之前会校验 text 非空；这里直接复制到剪贴板。
        await _copyToClipboard(result.text);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已复制到剪贴板'), duration: Duration(seconds: 1)),
        );
        break;
      case AiAssistAction.insert:
        // 插入到当前光标位置
        final sel = _valueCtrl.selection;
        final start = sel.isValid ? sel.start : _valueCtrl.text.length;
        final end = sel.isValid ? sel.end : _valueCtrl.text.length;
        final newText = _valueCtrl.text.replaceRange(start, end, result.text);
        _valueCtrl.value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(offset: start + result.text.length),
        );
        setState(() {});
        break;
      case AiAssistAction.replace:
        _valueCtrl.value = TextEditingValue(
          text: result.text,
          selection: TextSelection.collapsed(offset: result.text.length),
        );
        setState(() {});
        break;
    }
  }

  Future<void> _copyToClipboard(String text) async {
    // dart:ui 里也提供 setClipboardData，但这里走 services 包保持依赖集中。
    // 避免新增 import，直接用 Flutter API。
    // ignore: avoid_print
    // print 留着会打日志；这里改用 Clipboard.setData
    await _clipboardSet(text);
  }

  Future<void> _clipboardSet(String text) async {
    // 拆出来只是为了方便后续替换实现（比如未来用 Clipboard.kTextPlain 之类）
    await Clipboard.setData(ClipboardData(text: text));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? '新建条目' : '编辑条目'),
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: widget.onBack),
        actions: [
          IconButton(
            icon: const Icon(Icons.auto_awesome),
            tooltip: 'AI 辅助',
            onPressed: () => _openAiAssist(),
          ),
          if (!_isNew)
            IconButton(icon: const Icon(Icons.delete), tooltip: '删除', onPressed: _delete),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Text('类型', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: EntryKind.values.map((k) {
                return FilterChip(
                  label: Text(k.displayName),
                  selected: _kind == k,
                  onSelected: (_) => setState(() => _kind = k),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _labelCtrl,
              decoration: const InputDecoration(labelText: '标题（Label）'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            // 正文输入框：除凭证（obscureText 必须配合单行）外，一律支持多行自由
            // 换行（Enter 直接插入换行，不会被当成"提交"），并给出较大的默认可视
            // 行数，避免"看起来只有一行"的错觉。
            TextField(
              controller: _valueCtrl,
              obscureText: _kind == EntryKind.credential && !_revealValue,
              maxLines: _kind == EntryKind.credential ? 1 : null,
              minLines: _kind == EntryKind.credential ? 1 : 12,
              keyboardType: _kind == EntryKind.credential
                  ? TextInputType.text
                  : TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              decoration: InputDecoration(
                labelText: _kind == EntryKind.credential ? '值（真实内容，默认隐藏）' : '正文 / Value',
                alignLabelWithHint: true,
                suffixIcon: _kind == EntryKind.credential
                    ? IconButton(
                        icon: Icon(_revealValue ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => _revealValue = !_revealValue),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            // 次要字段（标签/到期日/凭证提示）默认折叠，避免挤占正文的可视空间。
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: Text(
                  '更多信息（标签 / 到期日${_kind == EntryKind.credential ? ' / 提示' : ''}）',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                children: [
                  if (_kind == EntryKind.credential) ...[
                    TextField(
                      controller: _hintCtrl,
                      decoration: const InputDecoration(labelText: '非秘密提示 hint（例：ends 8a1f）'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // 快速选类目：点一下就追加到标签输入框，和 DSH Web 面板的行为一致——
                  // 标签本身就是分类，选完了还能继续手打新标签。
                  Builder(builder: (context) {
                    final categories = context.watch<VaultSession>().categories;
                    if (categories.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        spacing: 6,
                        children: categories.map((c) {
                          return ActionChip(
                            label: Text(c),
                            onPressed: () {
                              final current = _tagsCtrl.text
                                  .split(RegExp('[,，]'))
                                  .map((e) => e.trim())
                                  .where((e) => e.isNotEmpty)
                                  .toList();
                              if (!current.any((t) => t.toLowerCase() == c.toLowerCase())) {
                                current.add(c);
                                setState(() => _tagsCtrl.text = current.join(', '));
                              }
                            },
                          );
                        }).toList(),
                      ),
                    );
                  }),
                  TextField(
                    controller: _tagsCtrl,
                    decoration: const InputDecoration(labelText: '类目/标签（逗号分隔，如：工作, 家庭）'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _dueCtrl,
                    decoration: const InputDecoration(labelText: '到期日 YYYY-MM-DD（可选，仅笔记）'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                if (_saving) const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: _labelCtrl.text.trim().isNotEmpty && !_saving ? _save : null,
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
