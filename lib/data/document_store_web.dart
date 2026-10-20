import 'package:just_database/just_database.dart';

import 'document_store.dart';
import 'sql.dart';

Future<DocumentStore> openDocumentStore() async {
  final db = await JustDatabase.open('jve_documents');
  await db.execute('CREATE TABLE IF NOT EXISTS documents (id TEXT PRIMARY KEY, body TEXT)');
  return _DatabaseDocumentStore(db);
}

class _DatabaseDocumentStore implements DocumentStore {
  _DatabaseDocumentStore(this._db);

  final JustDatabase _db;

  @override
  Future<String?> read(String id) async {
    final r = await _db.query('SELECT body FROM documents WHERE id = ${sqlText(id)}');
    return r.rows.isEmpty ? null : r.rows.first['body'] as String?;
  }

  @override
  Future<void> write(String id, String contents) async {
    await _db.execute('DELETE FROM documents WHERE id = ${sqlText(id)}');
    await _db.execute('INSERT INTO documents (id, body) VALUES (${sqlText(id)}, ${sqlText(contents)})');
  }

  @override
  Future<void> delete(String id) async {
    await _db.execute('DELETE FROM documents WHERE id = ${sqlText(id)}');
  }
}
