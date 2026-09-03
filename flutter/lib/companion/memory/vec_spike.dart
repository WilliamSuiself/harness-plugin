import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

/// 阶段 0 技术 Spike：验证 sqlite-vec 扩展 + SQLCipher 加密能否在
/// 当前 Flutter/Android 项目里跑通。
///
/// 验证点（对应 docs/MemoryPet_Voice_Companion_Plan.md 阶段 0）：
///   1. sqlite3 (2.x, via sqlcipher_flutter_libs 提供的加密版原生库) 能否打开数据库
///   2. sqlcipher_flutter_libs 能否加密数据库（PRAGMA key）
///   3. sqlite-vec 的 loadable 扩展 (libvec0.so, jniLibs/arm64-v8a) 能否
///      通过 Sqlite3.ensureExtensionLoaded 加载并创建 vec0 虚拟表
///   4. 向量 KNN 检索 (MATCH ... ORDER BY distance) 结果是否正确
///
/// 用法：在需要时手动调用 [runVecSpike]，把返回的日志打到控制台观察。
/// 这不是产品代码，仅用于阶段 0 验证结论，验证通过后会被正式的
/// memory_store.dart / embedding_service.dart 取代。
Future<String> runVecSpike() async {
  final log = StringBuffer();
  void w(String s) {
    log.writeln(s);
    // ignore: avoid_print
    print('[vec_spike] $s');
  }

  try {
    w('--- 阶段0 Spike 开始 ---');

    // sqlcipher_flutter_libs 打的包只包含 libsqlcipher.so（不再包含常规
    // libsqlite3.so），必须显式告诉 sqlite3 包用这个库打开数据库，否则会
    // 报 "libsqlite3.so not found"。
    if (Platform.isAndroid) {
      open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
    }

    w('sqlite3 version: ${sqlite3.version}');

    // 提前注册 sqlite-vec 扩展。ensureExtensionLoaded 底层用的是
    // sqlite3_auto_extension，只对"注册之后新打开"的连接生效，必须放在
    // 所有 sqlite3.open() 调用之前，否则已打开的连接不会拥有 vec0 模块。
    final vecLib = DynamicLibrary.open('libvec0.so');
    sqlite3.ensureExtensionLoaded(
      SqliteExtension.inLibrary(vecLib, 'sqlite3_vec_init'),
    );
    w('sqlite-vec 扩展已注册（sqlite3_auto_extension）');

    // 1) 打开一个临时数据库文件（后续正式实现会放在 app 私有目录）
    final dir = await getApplicationDocumentsDirectory();
    final dbPath = '${dir.path}/vec_spike_test.db';
    final dbFile = File(dbPath);
    if (dbFile.existsSync()) dbFile.deleteSync();

    final db = sqlite3.open(dbPath);
    w('数据库已打开: $dbPath');

    // 2) SQLCipher 加密验证：设置 key，写入数据，关闭重开验证密钥生效
    db.execute("PRAGMA key = 'spike-test-passphrase';");
    db.execute('CREATE TABLE probe (id INTEGER PRIMARY KEY, val TEXT);');
    db.execute("INSERT INTO probe (val) VALUES ('sqlcipher-ok');");
    final probeRows = db.select('SELECT val FROM probe;');
    w('SQLCipher 写入/读取验证: ${probeRows.first['val']}');
    db.dispose();

    // 重新打开，故意不设 key，验证数据是否真的被加密（应无法读出明文表结构）
    final db2 = sqlite3.open(dbPath);
    var encryptedAsExpected = false;
    try {
      db2.select('SELECT * FROM probe;');
    } catch (e) {
      encryptedAsExpected = true;
      w('未提供 key 时读取失败（符合预期，说明确实加密了）: $e');
    }
    db2.dispose();
    if (!encryptedAsExpected) {
      w('⚠️ 警告：未提供 key 也能读到数据，说明 SQLCipher 未生效！');
    }

    // 重新打开并提供正确 key，继续做 vec 测试
    final db3 = sqlite3.open(dbPath);
    db3.execute("PRAGMA key = 'spike-test-passphrase';");

    // 3) 创建 vec0 虚拟表，写入几条向量，做一次 KNN 检索
    db3.execute('''
      CREATE VIRTUAL TABLE IF NOT EXISTS vec_probe USING vec0(
        embedding FLOAT[4]
      );
    ''');

    final rnd = Random(42);
    final vectors = List.generate(
      5,
      (i) => Float32List.fromList(
        List.generate(4, (_) => rnd.nextDouble() * 2 - 1),
      ),
    );
    for (var i = 0; i < vectors.length; i++) {
      db3.execute(
        'INSERT INTO vec_probe (rowid, embedding) VALUES (?, ?);',
        [i, vectors[i].buffer.asUint8List()],
      );
    }
    w('已插入 ${vectors.length} 条测试向量');

    final query = vectors[2]; // 用第 3 条向量本身做查询，期望 top1 = rowid 2
    final results = db3.select(
      '''
      SELECT rowid, distance FROM vec_probe
      WHERE embedding MATCH ?
      ORDER BY distance
      LIMIT 3;
      ''',
      [query.buffer.asUint8List()],
    );

    w('KNN 检索结果（应为 rowid=2 距离最近 ≈0）:');
    for (final row in results) {
      w('  rowid=${row['rowid']} distance=${row['distance']}');
    }

    final top1 = results.first['rowid'];
    if (top1 == 2) {
      w('✅ 向量检索结果符合预期');
    } else {
      w('⚠️ 向量检索结果与预期不符（top1=$top1，预期 2）');
    }

    db3.dispose();
    w('--- 阶段0 Spike 结束：全部步骤执行完毕 ---');
  } catch (e, st) {
    w('❌ Spike 失败: $e');
    w('$st');
  }

  return log.toString();
}
