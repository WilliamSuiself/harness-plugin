import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';
// 别名导入：这个文件自己也有个叫 open() 的实例方法，跟 sqlite3/open.dart 里
// 的顶层单例 `open` 撞名，用 sqlite3_open 前缀避免混淆。
import 'package:sqlite3/open.dart' as sqlite3_open;
import 'package:sqlite3/sqlite3.dart';

/// 记忆宠物的本地记忆库。
///
/// v1 范围：只做一张 `memories` 表，字段按 PRD §4.1.1 的 type 分类
/// （profile / rule / fact），不做 episode（对话原文）、也不做向量召回
/// ——记忆条数少的时候，直接全量注入上下文比引入 embedding pipeline 更
/// 简单可靠。曾经验证过 sqlite-vec 在 Android 上能跑通（结论见
/// docs/MemoryPet_Voice_Companion_Plan.md 阶段 0），但评估后判断这个版本
/// 的 sqlite-vec 本质是暴力扫描、算法上不比未来量级下"Dart 里过一遍算
/// cosine similarity"更快，反而多背负平台适配（iOS 无适配、模拟器/32位
/// 机型无 .so）和手动维护二进制的成本，所以没有把它接入生产——真的需要
/// 向量召回时，优先考虑纯 Dart 实现。
///
/// 加密：SQLCipher 方案（sqlcipher_flutter_libs + open.overrideFor）。密钥
/// 存在 flutter_secure_storage 里（AppPrefs.getOrCreateCompanionDbKey），
/// 跟 aiApiKey 同级，不是明文。
class MemoryType {
  static const profile = 'profile';
  static const rule = 'rule';
  static const fact = 'fact';

  static const all = [profile, rule, fact];
}

class MemoryEntry {
  final int id;
  final String type;
  final String content;
  final int createdAt;

  const MemoryEntry({
    required this.id,
    required this.type,
    required this.content,
    required this.createdAt,
  });
}

class CompanionMemoryStore {
  Database? _db;
  bool get isOpen => _db != null;

  /// 必须在使用前调用一次。[passphrase] 由上层（main.dart）从 AppPrefs
  /// 取出/生成后传入，这里不关心密钥怎么来的。
  Future<void> open(String passphrase) async {
    if (_db != null) return;

    if (Platform.isAndroid) {
      sqlite3_open.open.overrideFor(
        sqlite3_open.OperatingSystem.android,
        openCipherOnAndroid,
      );
    }

    final dir = await getApplicationDocumentsDirectory();
    final dbPath = '${dir.path}/companion_memory.db';
    final db = sqlite3.open(dbPath);
    db.execute("PRAGMA key = '${_escape(passphrase)}';");

    // PRAGMA key 之后紧跟一次真实查询才能确认密钥是否正确（SQLCipher 的
    // "key 错误"不会在 PRAGMA 那一行报错，而是在第一次真正访问页面时报
    // "file is not a database"）。
    db.execute('''
      CREATE TABLE IF NOT EXISTS memories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type TEXT NOT NULL,
        content TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
    ''');

    _db = db;
  }

  String _escape(String s) => s.replaceAll("'", "''");

  Future<int> save({required String type, required String content}) async {
    final db = _requireDb();
    db.execute(
      'INSERT INTO memories (type, content, created_at) VALUES (?, ?, ?);',
      [type, content, DateTime.now().millisecondsSinceEpoch],
    );
    return db.lastInsertRowId;
  }

  List<MemoryEntry> listAll() {
    final db = _requireDb();
    final rows = db.select(
      'SELECT id, type, content, created_at FROM memories ORDER BY created_at DESC;',
    );
    return rows
        .map((r) => MemoryEntry(
              id: r['id'] as int,
              type: r['type'] as String,
              content: r['content'] as String,
              createdAt: r['created_at'] as int,
            ))
        .toList();
  }

  void delete(int id) {
    final db = _requireDb();
    db.execute('DELETE FROM memories WHERE id = ?;', [id]);
  }

  void deleteAll() {
    final db = _requireDb();
    db.execute('DELETE FROM memories;');
  }

  Database _requireDb() {
    final db = _db;
    if (db == null) {
      throw StateError('CompanionMemoryStore.open() 还没调用就被使用了');
    }
    return db;
  }

  void close() {
    _db?.dispose();
    _db = null;
  }
}
