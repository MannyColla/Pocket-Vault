import 'package:path/path.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

class VaultDbService {
  Database? _db;

  Future<void> init(String aesMasterPassword) async {
    final dbPath = join(await getDatabasesPath(), 'pocket_vault_encrypted.db');

    _db = await openDatabase(
      dbPath,
      password: aesMasterPassword,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE documents (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            category TEXT NOT NULL,
            encrypted_file_path TEXT NOT NULL,
            expiry_date TEXT,
            created_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE VIRTUAL TABLE documents_fts USING fts5(
            doc_id UNINDEXED,
            title,
            category,
            ocr_text,
            tokenize = 'porter unicode61'
          )
        ''');
      },
    );
  }

  Future<int> insertDocument({
    required String title,
    required String category,
    required String encryptedFilePath,
    required String ocrText,
    String? expiryDate,
  }) async {
    final db = _db!;
    final docId = await db.insert('documents', {
      'title': title,
      'category': category,
      'encrypted_file_path': encryptedFilePath,
      'expiry_date': expiryDate,
      'created_at': DateTime.now().toIso8601String(),
    });

    await db.insert('documents_fts', {
      'doc_id': docId,
      'title': title,
      'category': category,
      'ocr_text': ocrText,
    });

    return docId;
  }

  Future<void> deleteDocument(int docId) async {
    final db = _db!;
    await db.delete('documents', where: 'id = ?', whereArgs: [docId]);
    await db.delete('documents_fts', where: 'doc_id = ?', whereArgs: [docId]);
  }

  Future<List<Map<String, dynamic>>> searchDocuments(String query) async {
    final db = _db!;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return db.query('documents', orderBy: 'created_at DESC');
    }

    final ftsQuery = trimmed
        .split(RegExp(r'\s+'))
        .map((word) => '${word.replaceAll('"', '')}*')
        .join(' ');

    return db.rawQuery('''
      SELECT d.*, snippet(documents_fts, 3, '[', ']', '...', 12) AS match_snippet
      FROM documents d
      JOIN documents_fts fts ON d.id = fts.doc_id
      WHERE documents_fts MATCH ?
      ORDER BY rank
    ''', [ftsQuery]);
  }

  Future<String?> getOcrText(int docId) async {
    final db = _db!;
    final rows = await db.query(
      'documents_fts',
      columns: ['ocr_text'],
      where: 'doc_id = ?',
      whereArgs: [docId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['ocr_text'] as String?;
  }
}
