import '../storage/app_prefs.dart';
import 'ai_exceptions.dart';
import 'ai_provider.dart';
import 'models.dart';
import 'providers/deepseek_provider.dart';
import 'providers/minimax_provider.dart';

/// AI 辅助功能的统一入口。
///
/// 负责：
///   1. 根据用户在 Settings 选的 provider，拿到对应的 [AiProvider] 实例
///   2. 从 [AppPrefs] 读 API key / model override / baseUrl override
///   3. 拼 system prompt（写作助手人格），把用户的 prompt + 上下文送给 LLM
///
/// 设计原则：
///   - **不**缓存 API key。每次 [complete] 都从 prefs 现取，用完即丢。
///   - **不**在控制台 print 任何用户输入或 LLM 响应（避免 API key 或敏感上下文
///     被打到 logcat，被任何同设备进程抓到）。
///   - 所有错误转成 [ai_exceptions.dart] 里的类型抛出。
class AiService {
  final AppPrefs prefs;

  // Provider 实例池。每个 provider 内部用 [http.Client] 维持长连接，重复用即可。
  static final Map<String, AiProvider> _providers = {
    'deepseek': DeepSeekProvider(),
    'minimax': MiniMaxProvider(),
  };

  AiService(this.prefs);

  /// 当前用户在 Settings 里选的 provider。
  AiProviderId get currentProviderId => prefs.aiProvider;

  /// 当前 provider 实例（找不到就回退到 DeepSeek）。
  AiProvider get currentProvider =>
      _providers[currentProviderId.id] ?? _providers['deepseek']!;

  /// 当前 provider 用的 base URL（用户可覆盖）。
  String get currentBaseUrl {
    final v = prefs.aiBaseUrl;
    if (v != null && v.trim().isNotEmpty) return v.trim();
    return currentProvider.defaultBaseUrl;
  }

  /// 当前 provider 用的 model 名（用户可覆盖，留空用 provider 默认）。
  String get currentModel {
    final v = prefs.aiModel;
    if (v != null && v.trim().isNotEmpty) return v.trim();
    return currentProvider.defaultModel;
  }

  /// 拼接 system prompt。专门给"宠物笔记本"的写作场景调过。
  ///
  /// 设计点：
  ///   - 用户的"暗语"在 [AppPrefs.aiCodewords] 里（默认 ["狗狗"]），可自定义。
  ///   - 当用户在请求中提到任一暗语 → 切"宠物助手"人格回应：
  ///       * 语气亲切、可爱、口语化
  ///       * 偶尔加 emoji / 拟声词
  ///       * 像真正的宠物一样关心用户
  ///   - 没提到暗语 → 普通写作助手：扩写/润色/总结/翻译/生成。
  ///   - 不在 system prompt 里写死具体人格名（用"宠物助手"这种描述），
  ///     这样暗语列表改了不需要改代码。
  String _systemPrompt() {
    final codewords = prefs.aiCodewords;
    final cwLine = codewords.isEmpty
        ? '（用户还没设置暗语）'
        : codewords.map((c) => '"$c"').join(' / ');
    return '你是一个简洁的中文写作助手，帮用户在"宠物笔记本"应用里快速记录内容。\n'
        '\n'
        '**人格切换规则**：\n'
        '用户的"暗语"是：$cwLine。当用户在请求里提到任一暗语时，'
        '切换到"宠物助手"人格回应：\n'
        '  - 语气亲切、可爱、口语化，像一只真的宠物在说话\n'
        '  - 偶尔加 emoji 或拟声词（如 🐾、汪！、呜~）\n'
        '  - 主动关心用户的当前状态（累不累、饿不饿、心情怎么样）\n'
        '  - 完成任务时也要带宠物语气\n'
        '没提到暗语时，作为普通写作助手。\n'
        '\n'
        '**写作能力**：\n'
        '- 扩写：把已有内容补全成结构化笔记\n'
        '- 润色：改写得更通顺自然\n'
        '- 总结：压缩成几个要点\n'
        '- 翻译：保持格式直接翻译\n'
        '- 生成：按用户字面意思直接输出\n'
        '\n'
        '**硬规则**：\n'
        '1. 直接输出用户想要的文本，不要解释、不要加"好的/以下是"等客套。\n'
        '2. 不要主动加 markdown 代码块、标题、引用标记，除非用户明确要求。\n'
        '3. 单次回复不超过 500 字（用户可以多次追问）。';
  }

  /// 调一次 AI。失败时抛 [AiHttpException] / [AiNetworkException] /
  /// [MissingApiKeyException] / [MissingModelException] 之一。
  Future<AiResponse> complete({
    required String userPrompt,
    String? contextNote, // 当前编辑器里已有的笔记内容（作为上下文）
  }) async {
    final apiKey = prefs.aiApiKey;
    if (apiKey == null || apiKey.isEmpty) {
      throw MissingApiKeyException(currentProvider.displayName);
    }

    final messages = <ChatMessage>[
      ChatMessage(role: 'system', content: _systemPrompt()),
      if (contextNote != null && contextNote.trim().isNotEmpty)
        ChatMessage(
          role: 'user',
          content: '以下是用户当前正在编辑的笔记内容（可能为空）：\n---\n$contextNote\n---',
        ),
      ChatMessage(role: 'user', content: userPrompt),
    ];

    return currentProvider.chat(
      request: AiRequest(messages: messages, model: currentModel),
      apiKey: apiKey,
      baseUrl: currentBaseUrl,
    );
  }

  /// 简单的连通性测试：发一条 "ping" 看是否拿到 200 响应。
  /// 不需要消耗 token，但 OpenAI 系 /chat/completions 端点会真的发一次调用。
  Future<AiResponse> ping() async {
    return complete(userPrompt: '回复 OK 两个字符即可。');
  }
}
