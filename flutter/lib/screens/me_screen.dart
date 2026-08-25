import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../storage/app_prefs.dart';
import '../sync/sync_orchestrator.dart';
import 'settings_screen.dart';

/// "我" 底栏屏。
///
/// 内容：
///   - 当前云同步状态（已登录 / 未登录 + 一键同步按钮）
///   - "设置" 入口（点开推到现有 SettingsScreen）
///   - app info（版本号等）
class MeScreen extends StatelessWidget {
  const MeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<AppPrefs>();
    final sync = context.read<SyncOrchestrator>();
    final loggedIn = prefs.sessionToken != null && prefs.sessionToken!.isNotEmpty;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: const Text('我'),
            pinned: true,
          ),
          // 云同步状态
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                '云同步',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: ListTile(
              leading: Icon(
                loggedIn ? Icons.cloud_done : Icons.cloud_off,
                color: loggedIn
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              title: Text(loggedIn ? '已登录 ${prefs.username ?? ""}' : '未连接云'),
              subtitle: Text(
                loggedIn
                    ? '当前版本 v${prefs.lastSyncVersion} · '
                        '${prefs.lastSyncAt > 0 ? "已同步" : "从未同步"}'
                    : '去设置里配置 serverUrl / 云账号',
              ),
              trailing: TextButton(
                onPressed: () => _syncNow(context, sync),
                child: const Text('立即同步'),
              ),
            ),
          ),
          // 设置入口
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                '偏好',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: ListTile(
              leading: const Icon(Icons.settings),
              title: const Text('设置'),
              subtitle: const Text('云账号、AI 辅助、主题'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(onBack: () => Navigator.of(context).pop()),
                ),
              ),
            ),
          ),
          // app info
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                '关于',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('MemoryPets'),
              subtitle: const Text('版本 1.0.0 · 浮动伴侣 + 加密保险库'),
            ),
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
        ],
      ),
    );
  }

  Future<void> _syncNow(BuildContext context, SyncOrchestrator sync) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(content: Text('同步中…'), duration: Duration(seconds: 1)),
    );
    try {
      final outcome = await sync.syncNow();
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('已同步：${describeShort(outcome)}'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('同步失败：$e'), duration: const Duration(seconds: 2)),
      );
    }
  }

  String describeShort(Object outcome) {
    final s = outcome.toString();
    return s.length > 60 ? '${s.substring(0, 60)}…' : s;
  }
}
