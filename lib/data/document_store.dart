import 'document_store_io.dart' if (dart.library.js_interop) 'document_store_web.dart' as impl;

/// Stores whole project documents by id.
///
/// Native platforms keep one file per project; the web keeps them in
/// just_database (OPFS / IndexedDB backed).
abstract class DocumentStore {
  static Future<DocumentStore> open() => impl.openDocumentStore();

  Future<String?> read(String id);
  Future<void> write(String id, String contents);
  Future<void> delete(String id);
}
