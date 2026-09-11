// Basic smoke test: app boots and shows the Notes tab on first launch.
// （首启不再走 Setup / Unlock，直接进 RootScreen 的底栏 tab，默认停在"笔记"）

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:memorypets/ai/ai_service.dart';
import 'package:memorypets/api/cloud_sync_api.dart';
import 'package:memorypets/main.dart';
import 'package:memorypets/companion/embedding/embedding_service.dart';
import 'package:memorypets/companion/embedding/embedding_store.dart';
import 'package:memorypets/companion/embedding/note_retriever.dart';
import 'package:memorypets/companion/memory/memory_store.dart';
import 'package:memorypets/session/vault_session.dart';
import 'package:memorypets/storage/app_prefs.dart';
import 'package:memorypets/storage/vault_blob_store.dart';
import 'package:memorypets/sync/sync_orchestrator.dart';

void main() {
  testWidgets('shows Notes tab (empty state) on first launch', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPrefs();
    final blobStore = VaultBlobStore();
    await prefs.init();
    await blobStore.init();

    final session = VaultSession(blobStore);
    await session.bootstrap();
    final api = CloudSyncApi(prefs);
    final sync = SyncOrchestrator(
      api: api,
      blobStore: blobStore,
      session: session,
      prefs: prefs,
    );
    final ai = AiService(prefs);
    final companionMemoryStore = CompanionMemoryStore();
    final companionDbKey = await prefs.getOrCreateCompanionDbKey();
    await companionMemoryStore.open(companionDbKey);

    final embeddingService = EmbeddingService();
    final embeddingStore = EmbeddingStore();
    await embeddingStore.open(companionDbKey);
    final noteRetriever = NoteRetriever(
      embedding: embeddingService,
      store: embeddingStore,
      session: session,
    );

    // widget test 里 Image.asset 会去找 PlatformAssetBundle 里的资源，
    // 默认测试环境里没有这些图片（实际资源由 `flutter run` / 真实 device 提供）。
    // 用一个灰色方块代替，让 smoke test 不再依赖具体图片资源。
    Widget mockPetFrame(BuildContext _, String __) =>
        Container(color: Colors.grey);

    await tester.pumpWidget(MemoryPetsApp(
      appPrefs: prefs,
      blobStore: blobStore,
      session: session,
      sync: sync,
      ai: ai,
      companionMemoryStore: companionMemoryStore,
      embeddingService: embeddingService,
      embeddingStore: embeddingStore,
      noteRetriever: noteRetriever,
      petFrameBuilder: mockPetFrame,
    ));
    // 不用 pumpAndSettle —— 宠物动画是 repeating 的，永远 settle 不下来。
    // 单帧 pump 已经足够让 UI tree 渲染出来。
    await tester.pump();

    // 默认停在"笔记" tab（RootScreen._index == 2），AppBar 标题 + 空态文案
    expect(find.text('笔记'), findsWidgets);
    expect(find.text('还没有笔记'), findsOneWidget);

    // 底栏 4 个 tab 都渲染出来了
    expect(find.text('分类'), findsOneWidget);
    expect(find.text('我'), findsOneWidget);

    // 切到"宠物/暗语" tab（底栏第一个），现在就是陪伴页。默认暗语是"狗狗"，
    // 所以顶栏标题和底栏第一个标签都显示"狗狗"，输入框也会渲染。
    await tester.tap(find.byIcon(Icons.pets_outlined));
    await tester.pump();
    expect(find.text('狗狗'), findsWidgets);
  });
}