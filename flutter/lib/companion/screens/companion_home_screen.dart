import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ai/ai_service.dart';
import '../chat/companion_chat_service.dart';
import '../chat/memory_intent.dart';
import '../memory/memory_store.dart';
import '../speech/asr_service.dart';
import '../speech/tts_service.dart';
import 'companion_memory_screen.dart';
import '../../ai/models.dart' as ai_models;

class _ChatBubble {
  final String role; // user / assistant / system
  final String text;
  const _ChatBubble(this.role, this.text);
}

/// 记忆宠物对话主界面：文字/语音输入 + 文字/语音输出 + "记住"直达。
///
/// v1 范围（对应方案文档阶段 1-4 的简化整合版）：
///   - 没有流式对话（AiService 底层是一次性 HTTP 调用，不是 SSE），
///     回复是等 LLM 完整返回后一次性显示+播放，用户体感是"想一下才说"
///   - 没有 function calling，"记住"靠关键词兜底（memory_intent.dart）
///   - 没有向量召回，记忆全量注入 system prompt（数量少的时候够用）
class CompanionHomeScreen extends StatefulWidget {
  const CompanionHomeScreen({super.key});

  @override
  State<CompanionHomeScreen> createState() => _CompanionHomeScreenState();
}

class _CompanionHomeScreenState extends State<CompanionHomeScreen> {
  final _messages = <_ChatBubble>[];
  final _inputCtrl = TextEditingController();
  final _asr = AsrService();
  final _tts = TtsService();
  final _scrollCtrl = ScrollController();

  bool _busy = false;
  bool _recording = false;
  bool _asrDownloading = false;
  double _downloadProgress = 0;
  String? _error;

  @override
  void dispose() {
    _asr.dispose();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _ensureAsrReady() async {
    if (_asr.isReady) return;
    if (!await _asr.isModelDownloaded()) {
      setState(() {
        _asrDownloading = true;
        _downloadProgress = 0;
      });
      await _asr.downloadModel(
        onProgress: (p) => setState(() => _downloadProgress = p),
      );
      setState(() => _asrDownloading = false);
    }
    await _asr.init();
  }

  Future<void> _startRecording() async {
    setState(() => _error = null);
    try {
      await _ensureAsrReady();
    } catch (e) {
      setState(() => _error = '语音识别初始化失败: $e');
      return;
    }
    setState(() => _recording = true);
    await _asr.startListening(
      onPartial: (text) => setState(() => _inputCtrl.text = text),
    );
  }

  Future<void> _stopRecording() async {
    final text = await _asr.stopListening();
    setState(() {
      _recording = false;
      _inputCtrl.text = text;
    });
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _busy) return;
    _inputCtrl.clear();

    // 历史消息要在把这条新消息 push 进 _messages 之前截取，否则下面按角色
    // 过滤后再 take() 会把"要不要包含这条新消息"的边界算错。
    final history = _messages
        .where((m) => m.role == 'user' || m.role == 'assistant')
        .map((m) => ai_models.ChatMessage(role: m.role, content: m.text))
        .toList();

    setState(() {
      _messages.add(_ChatBubble('user', text));
      _error = null;
    });
    _scrollToBottom();

    final memoryStore = context.read<CompanionMemoryStore>();

    // 记忆直达：命中"记住 XXX"直接存库，不走 LLM。
    final memoryHit = MemoryIntentDetector.detect(text);
    if (memoryHit != null) {
      await memoryStore.save(type: MemoryType.fact, content: memoryHit.content);
      final reply = '已记住：${memoryHit.content}';
      setState(() => _messages.add(_ChatBubble('system', reply)));
      _scrollToBottom();
      await _tts.speak(reply);
      return;
    }

    setState(() => _busy = true);
    try {
      final aiService = context.read<AiService>();
      final chatService = CompanionChatService(
        aiService: aiService,
        memoryStore: memoryStore,
      );
      final resp = await chatService.send(userMessage: text, history: history);
      setState(() => _messages.add(_ChatBubble('assistant', resp.content)));
      _scrollToBottom();
      await _tts.speak(resp.content);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('记忆宠物'),
        actions: [
          IconButton(
            icon: const Icon(Icons.psychology_outlined),
            tooltip: '记忆管理',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CompanionMemoryScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_asrDownloading)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  Text('首次使用，正在下载语音识别模型…'),
                  LinearProgressIndicator(value: _downloadProgress),
                ],
              ),
            ),
          if (_error != null)
            Container(
              width: double.infinity,
              color: Colors.red.withValues(alpha: 0.1),
              padding: const EdgeInsets.all(8),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (_, i) => _buildBubble(_messages[i]),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildBubble(_ChatBubble m) {
    final isUser = m.role == 'user';
    final isSystem = m.role == 'system';
    final bg = isUser
        ? Colors.blue.withValues(alpha: 0.15)
        : isSystem
            ? Colors.amber.withValues(alpha: 0.15)
            : Colors.grey.withValues(alpha: 0.15);
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Text(m.text),
      ),
    );
  }

  Widget _buildInputBar() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _inputCtrl,
                decoration: const InputDecoration(
                  hintText: '说点什么，或者按住右边的麦克风…',
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onLongPressStart: (_) => _startRecording(),
              onLongPressEnd: (_) => _stopRecording(),
              child: CircleAvatar(
                backgroundColor: _recording ? Colors.redAccent : Colors.blueGrey,
                child: const Icon(Icons.mic, color: Colors.white),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.send),
              onPressed: _busy ? null : _send,
            ),
          ],
        ),
      ),
    );
  }
}
