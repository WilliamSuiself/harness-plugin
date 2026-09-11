import 'dart:math';

import '../../models/entry.dart';
import '../../session/vault_session.dart';
import 'embedding_service.dart';
import 'embedding_store.dart';
import 'retrieved_note.dart';

/// 基于本地 TFLite embedding 的笔记向量检索。
///
/// 把 Vault 里的 notebook 条目向量化后存在 [EmbeddingStore]，查询时算余弦相似
/// 度，返回 top-K 相关笔记给 companion 做 RAG 上下文。
class NoteRetriever {
  final EmbeddingService _embedding;
  final EmbeddingStore _store;
  final VaultSession _session;

  NoteRetriever({
    required EmbeddingService embedding,
    required EmbeddingStore store,
    required VaultSession session,
  })  : _embedding = embedding,
        _store = store,
        _session = session;

  /// 对 [query] 做向量检索，返回最相关的 [topK] 条笔记。
  ///
  /// 会先把 Vault 中还没有 embedding 的笔记向量化并落库；如果笔记有更新，
  /// 会重新计算对应向量。
  Future<List<RetrievedNote>> retrieve(String query, {int topK = 5}) async {
    if (_session.entries.isEmpty) return const [];

    await _ensureIndexed();

    final queryVec = await _embedding.embed(query);
    final rows = _store.listAll();

    final scored = <RetrievedNote>[];
    final entries = _session.entries;

    for (final row in rows) {
      final entry = entries.firstWhere(
        (e) => e.id == row.entryId,
        orElse: () => _emptyEntry,
      );
      if (entry == _emptyEntry) continue;

      final score = _cosineSimilarity(queryVec, row.vector);
      scored.add(RetrievedNote(
        entryId: entry.id,
        title: entry.label,
        content: entry.value,
        score: score,
      ));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(topK).toList();
  }

  Future<void> _ensureIndexed() async {
    final entries = _session.entries;
    for (final entry in entries) {
      final stored = _store.getRow(entry.id);
      if (stored != null && entry.updatedAt <= stored.updatedAt) {
        continue;
      }
      final text = '${entry.label}\n${entry.value}';
      final vector = await _embedding.embed(text);
      await _store.setVector(entry.id, vector, entry.updatedAt);
    }
  }

  double _cosineSimilarity(List<double> a, List<double> b) {
    double dot = 0;
    double na = 0;
    double nb = 0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    return dot / (sqrt(na) * sqrt(nb));
  }
}

// firstWhere 的 fallback，避免创建真实 Entry 对象时 id 为空。
final Entry _emptyEntry = Entry(
  id: '',
  kind: EntryKind.note,
  label: '',
  value: '',
  createdAt: 0,
  updatedAt: 0,
);
