import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'ai/ai_service.dart';
import 'api/cloud_sync_api.dart';
import 'companion/embedding/embedding_service.dart';
import 'companion/embedding/embedding_store.dart';
import 'companion/embedding/note_retriever.dart';
import 'companion/memory/memory_store.dart';
import 'screens/root_screen.dart';
import 'session/vault_session.dart';
import 'storage/app_prefs.dart';
import 'storage/vault_blob_store.dart';
import 'sync/sync_orchestrator.dart';
import 'theme/app_theme.dart';

Future<void> main({
  Widget Function(BuildContext, String assetPath)? petFrameBuilder,
}) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock the app to portrait. The notebook/editor layout is designed for a
  // tall viewport; rotating to landscape causes list/detail panes to
  // overflow rather than reflow. iOS/Android also need their own
  // declarations (Info.plist / AndroidManifest.xml) since this call only
  // restricts orientation WITHIN what the platform already allows.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  final appPrefs = AppPrefs();
  final blobStore = VaultBlobStore();
  await appPrefs.init();
  await blobStore.init();

  final session = VaultSession(blobStore);
  await session.bootstrap();

  final api = CloudSyncApi(appPrefs);
  final sync = SyncOrchestrator(
    api: api,
    blobStore: blobStore,
    session: session,
    prefs: appPrefs,
  );
  final ai = AiService(appPrefs);

  // 记忆宠物的本地记忆库。密钥丢一次生成、持久化在 SharedPreferences
  // （见 AppPrefs.getOrCreateCompanionDbKey 的说明），启动时打开一次。
  final companionMemoryStore = CompanionMemoryStore();
  final companionDbKey = await appPrefs.getOrCreateCompanionDbKey();
  await companionMemoryStore.open(companionDbKey);

  // 本地 RAG：笔记向量化与检索。
  final embeddingService = EmbeddingService();
  final embeddingStore = EmbeddingStore();
  await embeddingStore.open(companionDbKey);
  final noteRetriever = NoteRetriever(
    embedding: embeddingService,
    store: embeddingStore,
    session: session,
  );

  runApp(MemoryPetsApp(
    appPrefs: appPrefs,
    blobStore: blobStore,
    session: session,
    sync: sync,
    ai: ai,
    companionMemoryStore: companionMemoryStore,
    embeddingService: embeddingService,
    embeddingStore: embeddingStore,
    noteRetriever: noteRetriever,
    petFrameBuilder: petFrameBuilder,
  ));
}

class MemoryPetsApp extends StatelessWidget {
  final AppPrefs appPrefs;
  final VaultBlobStore blobStore;
  final VaultSession session;
  final SyncOrchestrator sync;
  final AiService ai;
  final CompanionMemoryStore companionMemoryStore;
  final EmbeddingService embeddingService;
  final EmbeddingStore embeddingStore;
  final NoteRetriever noteRetriever;
  final Widget Function(BuildContext, String assetPath)? petFrameBuilder;

  const MemoryPetsApp({
    super.key,
    required this.appPrefs,
    required this.blobStore,
    required this.session,
    required this.sync,
    required this.ai,
    required this.companionMemoryStore,
    required this.embeddingService,
    required this.embeddingStore,
    required this.noteRetriever,
    this.petFrameBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppPrefs>.value(value: appPrefs),
        ChangeNotifierProvider<VaultBlobStore>.value(value: blobStore),
        ChangeNotifierProvider<VaultSession>.value(value: session),
        Provider<SyncOrchestrator>.value(value: sync),
        Provider<AiService>.value(value: ai),
        Provider<CompanionMemoryStore>.value(value: companionMemoryStore),
        Provider<EmbeddingService>.value(value: embeddingService),
        Provider<EmbeddingStore>.value(value: embeddingStore),
        Provider<NoteRetriever>.value(value: noteRetriever),
      ],
      child: Consumer<AppPrefs>(
        builder: (context, prefs, _) {
          return MaterialApp(
            title: 'MemoryPets',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: prefs.darkMode ? ThemeMode.dark : ThemeMode.light,
            home: RootScreen(petFrameBuilder: petFrameBuilder),
          );
        },
      ),
    );
  }
}