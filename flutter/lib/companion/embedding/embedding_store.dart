import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';
import 'package:sqlite3/open.dart' as sqlite3_open;
import 'package:sqlite3/sqlite3.dart';

/// 笔记 embedding 的本地加密存储。
///
/// 与 companion memory 分开存（notebook 是 notebook，向量只是 companion 用来
/// 做 RAG 的派生缓存），但复用同一把 SQLCipher 密钥。
class EmbeddingStore {
  Database? _db;
  bool get isOpen => _db != null;

  Future<void> open(String passphrase) async {
    if (_db != null) return;

    if (Platform.isAndroid) {
      sqlite3_open.open.overrideFor(
        sqlite3_open.OperatingSystem.android,
        openCipherOnAndroid,
      );
    }

    final dir = await getApplicationDocumentsDirectory();
    final dbPath = '${dir.path}/note_embeddings.db';
    final db = sqlite3.open(dbPath);
    db.execute("PRAGMA key = '${_escape(passphrase)}';");

    db.execute('''
      CREATE TABLE IF NOT EXISTS note_embeddings (
        entry_id TEXT PRIMARY KEY,
        vector BLOB NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    _db = db;
  }

  String _escape(String s) => s.replaceAll("'", "''");

  /// 保存或更新一条笔记的向量。
  Future<void> setVector(
    String entryId,
    List<double> vector,
    int updatedAt,
  ) async {
    final db = _requireDb();
    final bytes = Float32List.fromList(vector).buffer.asUint8List();
    db.execute(
      'INSERT OR REPLACE INTO note_embeddings (entry_id, vector, updated_at) VALUES (?, ?, ?);',
      [entryId, bytes, updatedAt],
    );
  }

  /// 读取一条笔记的向量；不存在返回 null。
  List<double>? getVector(String entryId) {
    return getRow(entryId)?.vector;
  }

  /// 读取一条笔记的向量与更新时间；不存在返回 null。
  EmbeddingRow? getRow(String entryId) {
    final db = _requireDb();
    final rows = db.select(
      'SELECT entry_id, vector, updated_at FROM note_embeddings WHERE entry_id = ?;',
      [entryId],
    );
    if (rows.isEmpty) return null;
    return EmbeddingRow(
      entryId: rows.first['entry_id'] as String,
      vector: _decodeBlob(rows.first['vector'] as Uint8List),
      updatedAt: rows.first['updated_at'] as int,
    );
  }

  /// 返回表里所有向量和对应 entryId / updated_at。
  List<EmbeddingRow> listAll() {
    final db = _requireDb();
    final rows = db.select(
      'SELECT entry_id, vector, updated_at FROM note_embeddings;',
    );
    return rows
        .map((r) => EmbeddingRow(
              entryId: r['entry_id'] as String,
              vector: _decodeBlob(r['vector'] as Uint8List),
              updatedAt: r['updated_at'] as int,
            ))
        .toList();
  }

  void delete(String entryId) {
    final db = _requireDb();
    db.execute('DELETE FROM note_embeddings WHERE entry_id = ?;', [entryId]);
  }

  void close() {
    _db?.dispose();
    _db = null;
  }

  Database _requireDb() {
    final db = _db;
    if (db == null) {
      throw StateError('EmbeddingStore.open() 还没调用就被使用了');
    }
    return db;
  }

  List<double> _decodeBlob(Uint8List bytes) {
    final floats = Float32List.view(
      bytes.buffer,
      bytes.offsetInBytes,
      bytes.lengthInBytes ~/ 4,
    );
    return floats.toList();
  }
}

class EmbeddingRow {
  final String entryId;
  final List<double> vector;
  final int updatedAt;

  const EmbeddingRow({
    required this.entryId,
    required this.vector,
    required this.updatedAt,
  });
}
