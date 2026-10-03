import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../ai/ai_exceptions.dart';
import '../ai/ai_service.dart';
import '../ai/models.dart';
import '../api/cloud_sync_api.dart';
import '../storage/app_prefs.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback onBack;
  const SettingsScreen({super.key, required this.onBack});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _urlCtrl;
  late TextEditingController _userCtrl;
  late TextEditingController _tokenCtrl;
  late TextEditingController _cloudPwCtrl;

  // AI 配置相关 controllers
  late TextEditingController _aiKeyCtrl;
  late TextEditingController _aiModelCtrl;
  late TextEditingController _aiBaseUrlCtrl;
  late TextEditingController _aiCodewordsCtrl;

  // Jev 兜底分类相关 controllers
  late TextEditingController _jevKeyCtrl;
  late TextEditingController _jevBaseUrlCtrl;
  late TextEditingController _jevModelCtrl;

  String _cloudMsg = '';
  bool _cloudBusy = false;
  String _aiMsg = '';
  bool _aiTesting = false;
  String _jevMsg = '';

  @override
  void initState() {
    super.initState();
    final prefs = context.read<AppPrefs>();
    _urlCtrl = TextEditingController(text: prefs.serverUrl);
    _userCtrl = TextEditingController(text: prefs.username ?? '');
    _tokenCtrl = TextEditingController();
    // 默认也填上 AppPrefs 的云密码兜底值（调试期方便点一次登录就能跑通）。
    _cloudPwCtrl = TextEditingController(text: prefs.cloudMasterPassword ?? '');

    _aiKeyCtrl = TextEditingController(); // 不回显已存的 key，避免明文回填泄露
    _aiModelCtrl = TextEditingController(text: prefs.aiModel ?? '');
    _aiBaseUrlCtrl = TextEditingController(text: prefs.aiBaseUrl ?? '');
    _aiCodewordsCtrl = TextEditingController(text: prefs.aiCodewords.join(', '));

    _jevKeyCtrl = TextEditingController(); // 同样不回显
    _jevBaseUrlCtrl = TextEditingController(text: prefs.jevBaseUrl);
    _jevModelCtrl = TextEditingController(text: prefs.jevModel);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _tokenCtrl.dispose();
    _cloudPwCtrl.dispose();
    _aiKeyCtrl.dispose();
    _aiModelCtrl.dispose();
    _aiBaseUrlCtrl.dispose();
    _aiCodewordsCtrl.dispose();
    _jevKeyCtrl.dispose();
    _jevBaseUrlCtrl.dispose();
    _jevModelCtrl.dispose();
    super.dispose();
  }

  Future<void> _loginOrRegister() async {
    final username = _userCtrl.text.trim();
    final password = _cloudPwCtrl.text;
    final newUrl = _urlCtrl.text.trim();
    if (username.isEmpty || password.isEmpty) {
      setState(() => _cloudMsg = '请填用户名 + 云密码');
      return;
    }
    if (newUrl.isEmpty) {
      setState(() => _cloudMsg = '服务器地址不能为空');
      return;
    }
    setState(() {
      _cloudBusy = true;
      _cloudMsg = '连接中…';
    });
    final prefs = context.read<AppPrefs>();
    // 关键：先保存地址！CloudSyncApi 的 _uri() 是从 prefs.serverUrl 动态读，
    // 如果不先 setServerUrl，下面的 login/register 仍会用旧的 URL，导致报错信息里
    // 出现的是默认值 https://sync.example.com。
    await prefs.setServerUrl(newUrl);
    try {
      final api = CloudSyncApi(prefs);
      var resp = await api.login(username, password);
      if (!resp.ok) {
        resp = await api.register(username, password);
      }
      if (resp.ok && resp.token != null) {
        await prefs.setCloudAccount(username, resp.token!);
        await prefs.setCloudMasterPassword(password);
        if (!mounted) return;
        setState(() {
          _cloudMsg = '✅ 已登录 ${resp.token!.substring(0, resp.token!.length.clamp(0, 8))}…（服务器：$newUrl）';
          _cloudPwCtrl.clear();
        });
      } else {
        setState(() => _cloudMsg = '❌ ${resp.error ?? "登录失败"}（已尝试服务器：$newUrl）');
      }
    } catch (t) {
      setState(() => _cloudMsg = '❌ 网络错误：$t（已尝试服务器：$newUrl）');
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  Future<void> _saveCloudPasswordOnly() async {
    final pw = _cloudPwCtrl.text;
    if (pw.isEmpty) {
      setState(() => _cloudMsg = '云密码不能为空');
      return;
    }
    await context.read<AppPrefs>().setCloudMasterPassword(pw);
    if (!mounted) return;
    setState(() {
      _cloudMsg = '✅ 云密码已保存';
      _cloudPwCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<AppPrefs>();
    final loggedIn = prefs.sessionToken != null && prefs.sessionToken!.isNotEmpty;
    final lastSyncAt = prefs.lastSyncAt;
    final syncInfo = '当前版本 v${prefs.lastSyncVersion} · 上次同步 '
        '${lastSyncAt > 0 ? DateFormat.yMd().add_Hms().format(DateTime.fromMillisecondsSinceEpoch(lastSyncAt)) : "从未"}';
    final cloudPwSet = prefs.cloudMasterPassword != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: widget.onBack),
      ),
      body: ListView(
        children: [
          _SectionCard(
            icon: Icons.cloud_sync,
            title: '云同步',
            children: [
              TextField(
                controller: _urlCtrl,
                decoration: const InputDecoration(labelText: '服务器地址'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _userCtrl,
                decoration: InputDecoration(
                  labelText: '云账号用户名',
                  hintText: loggedIn ? '当前：${prefs.username ?? "—"}' : '新账号会一并注册',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _cloudPwCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: '云密码',
                  hintText: cloudPwSet ? '已保存 · 输入新值可修改' : '用于解开云端 vault envelope',
                ),
              ),
              const SizedBox(height: 8),
              Text('已登录：${loggedIn ? (prefs.username ?? "—") : "未登录"}',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              Text('云密码：${cloudPwSet ? "✅ 已配置" : "⚠️ 未配置（同步时会提示）"}',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              Text(syncInfo, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _cloudBusy ? null : _loginOrRegister,
                    icon: const Icon(Icons.login),
                    label: const Text('登录 / 注册并保存'),
                  ),
                  OutlinedButton(
                    onPressed: _cloudBusy ? null : _saveCloudPasswordOnly,
                    child: const Text('仅保存云密码'),
                  ),
                  OutlinedButton(
                    onPressed: () => prefs.setServerUrl(_urlCtrl.text.trim()),
                    child: const Text('保存地址'),
                  ),
                  if (loggedIn)
                    OutlinedButton(
                      onPressed: () async {
                        await prefs.clearCloudAccount();
                        await prefs.clearCloudMasterPassword();
                        if (mounted) setState(() => _cloudMsg = '已登出并清空云密码');
                      },
                      child: const Text('登出并清空云密码'),
                    ),
                ],
              ),
              if (_cloudMsg.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_cloudMsg,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ],
          ),
          _SectionCard(
            icon: Icons.pets,
            title: '关于',
            children: [
              const Text('宠物管家笔记本 — 进入无密码，同步时根据本设置里的云账号 / 云密码去云端取数据。'),
              const SizedBox(height: 8),
              Text('版本 1.0.0',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ],
          ),
          _SectionCard(
            icon: Icons.auto_awesome,
            title: 'AI 辅助',
            children: [
              const Text(
                '在编辑器里用暗语（如"狗狗"）触发，或点编辑器的 ✦ 按钮调用。'
                'API key 仅本机使用，存 SharedPreferences。',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              // Provider 选择
              DropdownButtonFormField<String>(
                value: prefs.aiProvider.id,
                decoration: const InputDecoration(labelText: '模型提供方'),
                items: AiProviderId.all
                    .map((p) => DropdownMenuItem(value: p.id, child: Text(p.displayName)))
                    .toList(),
                onChanged: (v) async {
                  if (v == null) return;
                  await prefs.setAiProvider(AiProviderId.fromId(v));
                  if (mounted) setState(() {});
                },
              ),
              const SizedBox(height: 12),
              // API key（不回显已存值；空 = 清空）
              TextField(
                controller: _aiKeyCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'API key',
                  hintText: prefs.aiApiKey == null
                      ? '请填（不会明文回显）'
                      : '已配置（${prefs.aiApiKey!.length} 字符），输入新值覆盖',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.save),
                    label: const Text('保存 key'),
                    onPressed: () async {
                      final v = _aiKeyCtrl.text.trim();
                      if (v.isEmpty) {
                        setState(() => _aiMsg = '❌ key 不能为空');
                        return;
                      }
                      await prefs.setAiApiKey(v);
                      if (!mounted) return;
                      _aiKeyCtrl.clear();
                      setState(() => _aiMsg = '✅ API key 已保存（${v.length} 字符）');
                    },
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('清空 key'),
                    onPressed: prefs.aiApiKey == null
                        ? null
                        : () async {
                            await prefs.setAiApiKey(null);
                            if (!mounted) return;
                            setState(() => _aiMsg = '✅ API key 已清空');
                          },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // 可选 model 覆盖
              TextField(
                controller: _aiModelCtrl,
                decoration: const InputDecoration(
                  labelText: '模型名（可选，留空用 provider 默认）',
                  hintText: '例：deepseek-chat / MiniMax-Text-01',
                ),
                onSubmitted: (v) async {
                  await prefs.setAiModel(v);
                  if (mounted) setState(() => _aiMsg = '✅ model 已保存：${v.isEmpty ? "(默认)" : v}');
                },
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.save_outlined),
                label: const Text('保存 model'),
                onPressed: () async {
                  await prefs.setAiModel(_aiModelCtrl.text);
                  if (!mounted) return;
                  setState(() => _aiMsg =
                      '✅ model 已保存：${_aiModelCtrl.text.isEmpty ? "(默认)" : _aiModelCtrl.text}');
                },
              ),
              const SizedBox(height: 12),
              // 可选 base URL 覆盖
              TextField(
                controller: _aiBaseUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'API base URL（可选，留空用 provider 默认）',
                  hintText: '例：https://api.deepseek.com/v1',
                ),
                onSubmitted: (v) async {
                  await prefs.setAiBaseUrl(v);
                  if (mounted) setState(() => _aiMsg = '✅ base URL 已保存：${v.isEmpty ? "(默认)" : v}');
                },
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.save_outlined),
                label: const Text('保存 base URL'),
                onPressed: () async {
                  await prefs.setAiBaseUrl(_aiBaseUrlCtrl.text);
                  if (!mounted) return;
                  setState(() => _aiMsg =
                      '✅ base URL 已保存：${_aiBaseUrlCtrl.text.isEmpty ? "(默认)" : _aiBaseUrlCtrl.text}');
                },
              ),
              const SizedBox(height: 12),
              // 暗语列表
              TextField(
                controller: _aiCodewordsCtrl,
                decoration: const InputDecoration(
                  labelText: '暗语列表（逗号分隔）',
                  hintText: '例：狗狗, 小助手, 宠物',
                ),
                onSubmitted: (v) async {
                  final list = v
                      .split(RegExp('[,，]'))
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .toList();
                  if (list.isEmpty) {
                    setState(() => _aiMsg = '❌ 至少要一个暗语');
                    return;
                  }
                  await prefs.setAiCodewords(list);
                  if (mounted) setState(() => _aiMsg = '✅ 暗语已保存：$list');
                },
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.save_outlined),
                label: const Text('保存暗语'),
                onPressed: () async {
                  final list = _aiCodewordsCtrl.text
                      .split(RegExp('[,，]'))
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .toList();
                  if (list.isEmpty) {
                    setState(() => _aiMsg = '❌ 至少要一个暗语');
                    return;
                  }
                  await prefs.setAiCodewords(list);
                  if (!mounted) return;
                  setState(() => _aiMsg = '✅ 暗语已保存：$list');
                },
              ),
              const SizedBox(height: 8),
              Text(
                '当前暗语：${prefs.aiCodewords.join(", ")}',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
              ),
              const SizedBox(height: 12),
              // 测试连接
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.wifi_tethering),
                    label: const Text('测试连接'),
                    onPressed: _aiTesting ? null : _testAiConnection,
                  ),
                ],
              ),
              if (_aiMsg.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_aiMsg,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ],
          ),
          _SectionCard(
            icon: Icons.psychology_alt_outlined,
            title: 'Jev 智能兜底（测试功能）',
            children: [
              const Text(
                '记忆宠物聊天里，本地关键词识别不出"提醒/记住"类请求时，'
                '用 Jev 再判断一次，命中会提示你换个说法重试（不会直接执行）。'
                '默认关闭；Jev 的 API key 跟上面"AI 辅助"的 key 是两个不同的 '
                'key，不能混用，需要单独去 knox.chat 申请。',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('启用 Jev 兜底'),
                value: prefs.jevEnabled,
                onChanged: (v) async {
                  await prefs.setJevEnabled(v);
                  if (mounted) setState(() {});
                },
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _jevKeyCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Jev API key',
                  hintText: prefs.jevApiKey == null
                      ? '请填（不会明文回显）'
                      : '已配置（${prefs.jevApiKey!.length} 字符），输入新值覆盖',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.save),
                    label: const Text('保存 key'),
                    onPressed: () async {
                      final v = _jevKeyCtrl.text.trim();
                      if (v.isEmpty) {
                        setState(() => _jevMsg = '❌ key 不能为空');
                        return;
                      }
                      await prefs.setJevApiKey(v);
                      if (!mounted) return;
                      _jevKeyCtrl.clear();
                      setState(() => _jevMsg = '✅ Jev API key 已保存（${v.length} 字符）');
                    },
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('清空 key'),
                    onPressed: prefs.jevApiKey == null
                        ? null
                        : () async {
                            await prefs.setJevApiKey(null);
                            if (!mounted) return;
                            setState(() => _jevMsg = '✅ Jev API key 已清空');
                          },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _jevModelCtrl,
                decoration: const InputDecoration(
                  labelText: '模型名（可选，留空用默认 jev-latest）',
                  hintText: '例：jev-1.13.0 / jev-preview',
                ),
                onSubmitted: (v) async {
                  await prefs.setJevModel(v);
                  if (mounted) setState(() => _jevMsg = '✅ model 已保存：${v.isEmpty ? "(默认)" : v}');
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _jevBaseUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'API base URL（可选，留空用默认 knox.chat）',
                  hintText: '例：https://api.knox.chat/v1',
                ),
                onSubmitted: (v) async {
                  await prefs.setJevBaseUrl(v);
                  if (mounted) setState(() => _jevMsg = '✅ base URL 已保存：${v.isEmpty ? "(默认)" : v}');
                },
              ),
              if (_jevMsg.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_jevMsg,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ],
          ),
          _SectionCard(
            title: '通用',
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('深色主题'),
                value: prefs.darkMode,
                onChanged: (v) => prefs.setDarkMode(v),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _testAiConnection() async {
    setState(() {
      _aiTesting = true;
      _aiMsg = '连接中…';
    });
    // 在 await 之前先把所有依赖从 BuildContext 拿到，避免
    // use_build_context_synchronously 警告 + 防止 widget 已 unmount。
    final prefs = context.read<AppPrefs>();
    final svc = context.read<AiService>();
    try {
      // 先把当前输入框的内容保存到 prefs，再调
      final key = _aiKeyCtrl.text.trim();
      if (key.isNotEmpty) {
        await prefs.setAiApiKey(key);
        _aiKeyCtrl.clear();
      }
      await prefs.setAiModel(_aiModelCtrl.text);
      await prefs.setAiBaseUrl(_aiBaseUrlCtrl.text);

      final resp = await svc.ping();
      if (!mounted) return;
      setState(() => _aiMsg = '✅ 连通 (${resp.model})：${resp.content}');
    } on MissingApiKeyException catch (e) {
      if (!mounted) return;
      setState(() => _aiMsg = '❌ ${e.toString()}');
    } on AiHttpException catch (e) {
      if (!mounted) return;
      setState(() => _aiMsg = '❌ ${e.toString()}');
    } on AiNetworkException catch (e) {
      if (!mounted) return;
      setState(() => _aiMsg = '❌ ${e.toString()}');
    } on AiInvalidResponseException catch (e) {
      if (!mounted) return;
      setState(() => _aiMsg = '❌ ${e.toString()}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _aiMsg = '❌ 未知错误：$e');
    } finally {
      if (mounted) setState(() => _aiTesting = false);
    }
  }
}

class _SectionCard extends StatelessWidget {
  final IconData? icon;
  final String title;
  final List<Widget> children;

  const _SectionCard({this.icon, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
              ],
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ],
      ),
    );
  }
}