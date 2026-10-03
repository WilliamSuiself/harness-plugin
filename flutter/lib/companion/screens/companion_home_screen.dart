import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ai/ai_service.dart';
import '../../ai/jev_client.dart';
import '../../storage/app_prefs.dart';
import '../audit/audit_log_store.dart';
import '../chat/companion_chat_service.dart';
import '../chat/memory_intent.dart';
import '../embedding/note_retriever.dart';
import '../embedding/retrieved_note.dart';
import '../memory/memory_store.dart';
import '../skills/jev_fallback_detector.dart';
import '../skills/reminder_intent.dart';
import '../skills/reminder_service.dart';
import '../speech/asr_service.dart';
import '../speech/tts_service.dart';
import 'companion_audit_screen.dart';
import 'companion_memory_screen.dart';
import '../../ai/models.dart' as ai_models;
import '../../widgets/pet_mini_avatar.dart';
import '../widgets/pet_reaction.dart';

class _ChatBubble {
  final String role; // user / assistant / system
  final String text;
  // 只有 assistant 消息才会有这些字段：生成它的模型名 + 这一轮注入的记忆/检索到的笔记
  // （PRD"模型是过客"+"这轮对话它看到了什么"的可见性要求）。
  final String? model;
  final List<MemoryEntry>? injectedMemories;
  final List<RetrievedNote>? retrievedNotes;
  // 提醒"设置成功"这一类 system 消息才会有：在气泡里配一个小的宠物反应
  // 动图（见 pet_reaction.dart 顶部素材说明），比纯文字更有"它真的记下来
  // 了"的反馈感。
  final bool showReminderSetReaction;
  const _ChatBubble(
    this.role,
    this.text, {
    this.model,
    this.injectedMemories,
    this.retrievedNotes,
    this.showReminderSetReaction = false,
  });
}

/// 记忆宠物对话主界面：文字/语音输入 + 文字/语音输出 + "记住"直达。
///
/// v1 范围（对应方案文档阶段 1-4 的简化整合版）：
///   - 没有流式对话（AiService 底层是一次性 HTTP 调用，不是 SSE），
///     回复是等 LLM 完整返回后一次性显示+播放，用户体感是"想一下才说"
///   - 没有 function calling，"记住"靠关键词兜底（memory_intent.dart）
///   - 没有向量召回，记忆全量注入 system prompt（数量少的时候够用）
class CompanionHomeScreen extends StatefulWidget {
  /// 顶栏标题，由 RootScreen 传入——要显示用户在 Settings 里设置的"暗语"
  /// 名字（默认"狗狗"），而不是硬编码"记忆宠物"。
  final String? title;
  const CompanionHomeScreen({super.key, this.title});

  @override
  State<CompanionHomeScreen> createState() => _CompanionHomeScreenState();
}

class _CompanionHomeScreenState extends State<CompanionHomeScreen> {
  final _messages = <_ChatBubble>[];
  final _inputCtrl = TextEditingController();
  final _asr = AsrService();
  final _tts = TtsService();
  final _scrollCtrl = ScrollController();
  final _auditLog = AuditLogStore();

  bool _busy = false;
  bool _recording = false;
  bool _asrDownloading = false;
  double _downloadProgress = 0;
  String? _error;
  // 语音输入/文字输入自动判断出声与否：语音说完的内容直接进这一轮回复
  // 用 TTS 念出来；手动打字发的只回文字，不占算力也不用等它念完。
  // ASR 写 _inputCtrl.text 是程序赋值，但 TextField.onChanged 对程序赋值
  // 和用户敲键盘是一视同仁的（EditableText 内部就是监听 controller），
  // 所以要用 _suppressOnChanged 包一下"是我们自己在改文本框"这段，
  // onChanged 才能准确分辨"用户是不是又用键盘动过这段文字"。
  bool _lastInputWasVoice = false;
  bool _suppressOnChanged = false;
  ReminderPermissionStatus _reminderPerm = const ReminderPermissionStatus(
    notificationsGranted: true,
    exactAlarmGranted: true,
    batteryOptimizationIgnored: true,
  );
  StreamSubscription<String>? _reminderSub;

  @override
  void initState() {
    super.initState();
    // 应用内提醒通道：App 活着时到点直接在这里弹卡片 + TTS 朗读，
    // 不依赖系统通知能不能弹出来（见 reminder_service.dart 的说明）。
    _reminderSub = ReminderService.dueRemindersInApp.listen(_showInAppReminder);
  }

  @override
  void dispose() {
    _reminderSub?.cancel();
    _asr.dispose();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _showInAppReminder(String content) {
    if (!mounted) return;
    // 打断当前播放的 TTS，让"到点提醒"优先出声。
    _tts.stop();
    _tts.speak('到时间啦，提醒你：$content');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('到时间啦'),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const PetReaction(
              folder: 'notified',
              frameCount: PetReactionFrames.notified,
              size: 72,
              duration: Duration(seconds: 2),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(content)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道啦'),
          ),
        ],
      ),
    );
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

  Future<void> _checkReminderPermissions() async {
    final status = await ReminderService.checkPermissions();
    if (mounted) setState(() => _reminderPerm = status);
  }

  Future<void> _requestReminderPermissions() async {
    await ReminderService.requestReliableDelivery();
    await _checkReminderPermissions();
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
    // 打断正在播放的 TTS：不然用户一边按住说话、上一轮回复还在耳边念叨，
    // 既吵又会让麦克风把 TTS 自己的声音录进去干扰识别。
    await _tts.stop();
    try {
      await _ensureAsrReady();
    } catch (e) {
      setState(() => _error = '语音识别初始化失败: $e');
      return;
    }
    setState(() => _recording = true);
    await _asr.startListening(
      onPartial: (text) => setState(() {
        _suppressOnChanged = true;
        _inputCtrl.text = text;
        _suppressOnChanged = false;
        _lastInputWasVoice = true;
      }),
    );
  }

  String _formatReminderTime(DateTime dt) {
    final now = DateTime.now();
    final isToday = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final hm = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    return isToday ? '今天 $hm' : '${dt.month}月${dt.day}日 $hm';
  }

  /// 按 Settings 里的 Jev 配置构造一个客户端；没开启 / 没填 key 时返回
  /// null，调用方（[JevFallbackDetector.detect]）据此直接跳过 Jev 兜底，
  /// 行为等同于这个功能不存在。每次都从 prefs 现读现建，跟 [AiService]
  /// 读 API key 的方式一致——不缓存客户端实例，用完即丢。
  JevClient? _buildJevClient(BuildContext context) {
    final prefs = context.read<AppPrefs>();
    if (!prefs.jevEnabled) return null;
    final apiKey = prefs.jevApiKey;
    if (apiKey == null || apiKey.isEmpty) return null;
    return JevClient(
      baseUrl: prefs.jevBaseUrl,
      apiKey: apiKey,
      model: prefs.jevModel,
    );
  }

  Future<void> _stopRecording() async {
    final text = await _asr.stopListening();
    setState(() {
      _recording = false;
      _suppressOnChanged = true;
      _inputCtrl.text = text;
      _suppressOnChanged = false;
      _lastInputWasVoice = true;
    });
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    if (_busy) {
      // 正在等 LLM/TTS 时新消息不能直接丢——静默吞掉会让用户以为"卡死
      // 了发不出去"（实测踩过这个坑）。给个明确的反馈。
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('我还在想上一条，等我说完再问~'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    // 消费掉这一轮的"是不是语音发的"标记：语音说完就发的（没再手动改字）
    // 才用 TTS 念回复，省算力也省用户等它念完的时间——手动打字发的只回
    // 文字。取值放在 clear() 之前一次性 snapshot 住，避免下一轮输入还没
    // 开始就被后面的逻辑污染。
    final isVoiceTurn = _lastInputWasVoice;
    _lastInputWasVoice = false;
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

    // 提醒直达：命中"提醒我 ... 分钟/小时后 ..."或"提醒我 今天/明天 HH:MM ..."
    // 直接调系统通知，不走 LLM。放在"记住"判断前面，避免"提醒我明天交房租"
    // 被"记住"规则误吞（两者的触发词不重叠，顺序其实不敏感，这里只是顺手
    // 把"动作类"判断放前面）。
    final reminderHit = ReminderIntentDetector.detect(text);
    // ignore: avoid_print
    print('[companion] reminder intent for "$text" -> $reminderHit');
    if (reminderHit != null) {
      try {
        await _checkReminderPermissions();
        final usedExact = await ReminderService.schedule(when: reminderHit.when, content: reminderHit.content);
        // ignore: avoid_print
        print('[companion] scheduled reminder at ${reminderHit.when} content=${reminderHit.content} usedExact=$usedExact');
        var reply = '好的，${_formatReminderTime(reminderHit.when)}提醒你：${reminderHit.content}';
        if (!usedExact) {
          reply += '。提醒可能因系统后台限制被延迟，建议开权限。';
        }
        setState(() => _messages.add(
              _ChatBubble('system', reply, showReminderSetReaction: true),
            ));
        _scrollToBottom();
        if (isVoiceTurn) await _tts.speak(reply);
      } catch (e, st) {
        // ignore: avoid_print
        print('[companion] reminder schedule failed: $e\n$st');
        setState(() => _error = '设置提醒失败: $e');
      }
      return;
    }

    // 记忆直达：命中"记住 XXX"直接存库，不走 LLM。
    final memoryHit = MemoryIntentDetector.detect(text);
    if (memoryHit != null) {
      await memoryStore.save(type: memoryHit.memoryType, content: memoryHit.content);
      final reply = '已记住：${memoryHit.content}';
      setState(() => _messages.add(_ChatBubble('system', reply)));
      _scrollToBottom();
      if (isVoiceTurn) await _tts.speak(reply);
      return;
    }

    // Jev 兜底：本地正则两个检测器都没命中——在真的把这句话当成"普通聊天"
    // 交给 LLM 之前，问一下 Jev 这像不像是一句被 regex 漏检的提醒/记忆请求
    // （比如语序不寻常、ASR 转写有出入）。Jev 只做分类不做抽取，所以命中时
    // 不会直接执行动作，只是提示用户换个说法重试——比"静默漏掉这条提醒"
    // 更安全。默认关闭（Settings 里没开 / 没配 key 时 _buildJevClient 返回
    // null），零行为变化。
    if (!mounted) return;
    final jevClient = _buildJevClient(context);
    final jevHit = await JevFallbackDetector.detect(
      client: jevClient,
      text: text,
    );
    if (!mounted) return;
    if (jevHit != null) {
      final reply = jevHit.kind == 'reminder'
          ? '这句话听起来像是想让我设置提醒，但我没听懂具体时间——'
              '能换个说法吗？比如"提醒我10分钟后喝水"或"提醒我明天9点开会"。'
          : '这句话听起来像是想让我记住点什么——'
              '能换个说法吗？比如"记住 XXX"或"记一下 XXX"。';
      setState(() => _messages.add(_ChatBubble('system', reply)));
      _scrollToBottom();
      if (isVoiceTurn) await _tts.speak(reply);
      return;
    }

    setState(() => _busy = true);
    try {
      final aiService = context.read<AiService>();
      final noteRetriever = context.read<NoteRetriever>();
      final chatService = CompanionChatService(
        aiService: aiService,
        memoryStore: memoryStore,
        noteRetriever: noteRetriever,
      );
      final result = await chatService.send(userMessage: text, history: history);
      final resp = result.response;
      setState(() => _messages.add(_ChatBubble(
            'assistant',
            resp.content,
            model: resp.model,
            injectedMemories: result.injectedMemories,
            retrievedNotes: result.retrievedNotes,
          )));
      _scrollToBottom();
      _auditLog.log(AuditEntry(
        timestamp: DateTime.now(),
        model: resp.model,
        userMessagePreview: text.length > 40 ? '${text.substring(0, 40)}…' : text,
        injectedMemories: result.injectedMemories,
        retrievedNotes: result.retrievedNotes,
        promptTokens: resp.promptTokens,
        completionTokens: resp.completionTokens,
      ));
      if (isVoiceTurn) await _tts.speak(resp.content);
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
        title: Text(widget.title ?? '记忆宠物'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: '审计日志',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CompanionAuditScreen(auditLog: _auditLog),
              ),
            ),
          ),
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
          if (!_reminderPerm.allGood)
            Container(
              width: double.infinity,
              color: Colors.amber.withValues(alpha: 0.15),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '提醒要准时触发需要打开"精确闹钟"并关闭"电池优化"，'
                      '否则系统可能吞掉提醒。',
                      style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
                    ),
                  ),
                  TextButton(
                    onPressed: _requestReminderPermissions,
                    child: const Text('去设置'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (_, i) => _buildBubble(_messages[i]),
            ),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  PetReaction(
                    folder: 'checking',
                    frameCount: PetReactionFrames.checking,
                    size: 28,
                    duration: Duration(milliseconds: 1500),
                  ),
                  SizedBox(width: 8),
                  Text('正在想…', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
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
    final alignment = isUser ? Alignment.centerRight : Alignment.centerLeft;
    final crossAxisAlignment = isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start;

    return Column(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        Align(
          alignment: alignment,
          child: Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            constraints: const BoxConstraints(maxWidth: 280),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
            child: m.showReminderSetReaction
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PetReaction(
                        folder: 'reminder_set',
                        frameCount: PetReactionFrames.reminderSet,
                        size: 36,
                        duration: Duration(seconds: 2),
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: Text(m.text)),
                    ],
                  )
                : Text(m.text),
          ),
        ),
        // "模型是过客"：每条 assistant 消息标注生成它的模型名，用户能直观
        // 感受到换模型不丢上下文。同一行放"本轮看到的记忆"入口
        // （PRD §4.1.5 记忆透明度）。
        if (m.model != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
            child: GestureDetector(
              onTap: ((m.injectedMemories?.isNotEmpty ?? false) ||
                      (m.retrievedNotes?.isNotEmpty ?? false))
                  ? () => _showInjectedContext(
                        m.injectedMemories ?? const [],
                        m.retrievedNotes ?? const [],
                      )
                  : null,
              child: Text(
                _injectedContextText(m.model!, m.injectedMemories, m.retrievedNotes),
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey.shade600,
                  decoration: ((m.injectedMemories?.isNotEmpty ?? false) ||
                          (m.retrievedNotes?.isNotEmpty ?? false))
                      ? TextDecoration.underline
                      : null,
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _injectedContextText(
    String model,
    List<MemoryEntry>? memories,
    List<RetrievedNote>? notes,
  ) {
    final mCount = memories?.length ?? 0;
    final nCount = notes?.length ?? 0;
    if (mCount == 0 && nCount == 0) return model;
    final parts = <String>[model];
    if (mCount > 0) parts.add('本轮看到了 $mCount 条记忆');
    if (nCount > 0) parts.add('检索到 $nCount 条笔记');
    return parts.join(' · ');
  }

  void _showInjectedContext(
    List<MemoryEntry> memories,
    List<RetrievedNote> notes,
  ) {
    final children = <Widget>[];
    if (memories.isNotEmpty) {
      children.add(const ListTile(
        dense: true,
        title: Text('记忆', style: TextStyle(fontWeight: FontWeight.bold)),
      ));
      for (final m in memories) {
        children.add(ListTile(
          dense: true,
          leading: Text('[${m.type}]'),
          title: Text(m.content),
        ));
      }
    }
    if (notes.isNotEmpty) {
      if (children.isNotEmpty) children.add(const Divider());
      children.add(const ListTile(
        dense: true,
        title: Text('检索到的笔记', style: TextStyle(fontWeight: FontWeight.bold)),
      ));
      for (final n in notes) {
        children.add(ListTile(
          dense: true,
          leading: Text('${(n.score * 100).toStringAsFixed(0)}%'),
          title: Text(n.summary),
        ));
      }
    }

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('这一轮参考了哪些内容'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: children,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        ],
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
                  hintText: '说点什么，或试试"提醒我10分钟后喝水"…',
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                // 语音识别结果送进框里之后，用户还用键盘手动改过字——那就
                // 不再算"语音这一轮"了，回复也就不用再念出来。
                onChanged: (_) {
                  if (_suppressOnChanged) return;
                  _lastInputWasVoice = false;
                },
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              // 单击发送当前输入框里的文字；长按开始/结束语音。
              onTap: _busy ? null : _send,
              onLongPressStart: (_) => _startRecording(),
              onLongPressEnd: (_) => _stopRecording(),
              child: PetMiniAvatar(active: _recording),
            ),
          ],
        ),
      ),
    );
  }
}
