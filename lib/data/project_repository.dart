import 'package:flutter/foundation.dart';
import 'package:just_database/just_database.dart';
import 'package:just_video_engine/just_video_engine.dart';

import 'document_store.dart';
import 'sql.dart';

/// Row shown in the project library.
@immutable
class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.name,
    required this.modifiedAtMs,
    required this.durationUs,
    required this.width,
    required this.height,
    this.coverUri,
    this.coverTimeUs = 0,
    this.clipCount = 0,
  });

  final String id;
  final String name;
  final int modifiedAtMs;
  final int durationUs;
  final int width;
  final int height;

  /// Source used for the library thumbnail (first visual clip).
  final String? coverUri;
  final int coverTimeUs;
  final int clipCount;

  factory ProjectSummary.of(Project project) {
    String? coverUri;
    var coverTime = 0;
    final main = project.mainTrack;
    final first = main == null || main.clips.isEmpty ? null : main.clips.first;
    if (first != null) {
      coverUri = project.assetOf(first)?.uri;
      coverTime = first.sourceStartUs;
    }
    return ProjectSummary(
      id: project.id,
      name: project.name,
      modifiedAtMs: project.modifiedAtMs,
      durationUs: project.durationUs,
      width: project.settings.width,
      height: project.settings.height,
      coverUri: coverUri,
      coverTimeUs: coverTime,
      clipCount: project.allClips.length,
    );
  }

  static ProjectSummary fromRow(Map<String, dynamic> row) => ProjectSummary(
    id: row['uid'] as String,
    name: row['name'] as String? ?? 'Untitled',
    modifiedAtMs: (row['modified_at'] as num?)?.toInt() ?? 0,
    durationUs: (row['duration_us'] as num?)?.toInt() ?? 0,
    width: (row['width'] as num?)?.toInt() ?? 1080,
    height: (row['height'] as num?)?.toInt() ?? 1920,
    coverUri: row['cover_uri'] as String?,
    coverTimeUs: (row['cover_time_us'] as num?)?.toInt() ?? 0,
    clipCount: (row['clip_count'] as num?)?.toInt() ?? 0,
  );
}

/// Project library: an index in just_database plus one document per project.
/// Templates are stored the same way in their own index.
class ProjectRepository {
  ProjectRepository._(this._db, this._documents);

  static Future<ProjectRepository> open() async {
    final db = await JustDatabase.open('jve_library');
    for (final table in const ['projects', 'templates']) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS $table (
          uid TEXT PRIMARY KEY,
          name TEXT,
          modified_at INTEGER,
          duration_us INTEGER,
          width INTEGER,
          height INTEGER,
          cover_uri TEXT,
          cover_time_us INTEGER,
          clip_count INTEGER
        )
      ''');
    }
    return ProjectRepository._(db, await DocumentStore.open());
  }

  final JustDatabase _db;
  final DocumentStore _documents;

  /// Bumped whenever the library changes, so lists can refresh.
  final ValueNotifier<int> revision = ValueNotifier(0);

  Future<List<ProjectSummary>> list() => _list('projects');

  Future<List<ProjectSummary>> listTemplates() => _list('templates');

  Future<List<ProjectSummary>> _list(String table) async {
    final r = await _db.query('SELECT * FROM $table ORDER BY modified_at DESC');
    return [for (final row in r.rows) ProjectSummary.fromRow(row)];
  }

  Project create({required String name, required ProjectSettings settings}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return Placement.ensureMainTrack(
      Project(id: newId('p'), name: name, createdAtMs: now, modifiedAtMs: now, settings: settings),
    );
  }

  Future<Project?> load(String id) async {
    final source = await _documents.read(id);
    return source == null ? null : ProjectCodec.decodeString(source);
  }

  Future<void> save(Project project) => _save('projects', project);

  /// Stores [template] (a project whose media clips are slots).
  Future<void> saveTemplate(Project template) => _save('templates', template);

  Future<void> _save(String table, Project project) async {
    await _documents.write(project.id, ProjectCodec.encodeString(project));
    final s = ProjectSummary.of(project);
    await _db.execute('DELETE FROM $table WHERE uid = ${sqlText(s.id)}');
    await _db.execute('''
      INSERT INTO $table (uid, name, modified_at, duration_us, width, height, cover_uri, cover_time_us, clip_count)
      VALUES (${sqlText(s.id)}, ${sqlText(s.name)}, ${s.modifiedAtMs}, ${s.durationUs},
              ${s.width}, ${s.height}, ${sqlText(s.coverUri)}, ${s.coverTimeUs}, ${s.clipCount})
    ''');
    revision.value++;
  }

  /// Copies project [id] into the templates.
  Future<Project?> saveAsTemplate(String id, {String? name}) async {
    final project = await load(id);
    if (project == null) return null;
    final template = _copy(project, newId('t'), name ?? project.name);
    await saveTemplate(template);
    return template;
  }

  /// A new project from template [id] with [media] put into its slots
  /// (in [TemplateSlots] order; slots without media keep the template's).
  Future<Project?> createFromTemplate(String id, List<MediaAsset> media, {required String name}) async {
    final template = await load(id);
    if (template == null) return null;
    final slots = TemplateSlots.of(template);
    final fill = FillTemplate({for (var i = 0; i < slots.length && i < media.length; i++) slots[i].id: media[i]});
    final project = _copy(fill.apply(template), newId('p'), name);
    await save(project);
    return project;
  }

  /// Every file URI any project or template uses.
  Future<Set<String>> referencedUris() async {
    final uris = <String>{};
    for (final s in [...await list(), ...await listTemplates()]) {
      final project = await load(s.id);
      if (project != null) uris.addAll(ProjectBundle.dependencies(project).keys);
    }
    return uris;
  }

  Future<void> deleteTemplate(String id) async {
    await _documents.delete(id);
    await _db.execute('DELETE FROM templates WHERE uid = ${sqlText(id)}');
    revision.value++;
  }

  static Project _copy(Project project, String id, String name) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return Project.fromJson({...project.toJson(), 'id': id, 'name': name, 'createdAtMs': now, 'modifiedAtMs': now});
  }

  Future<Project?> duplicate(String id) async {
    final project = await load(id);
    if (project == null) return null;
    final copy = _copy(project, newId('p'), '${project.name} copy');
    await save(copy);
    return copy;
  }

  Future<void> rename(String id, String name) async {
    final project = await load(id);
    if (project == null) return;
    await save(project.copyWith(name: name, modifiedAtMs: DateTime.now().millisecondsSinceEpoch));
  }

  Future<void> delete(String id) async {
    await _documents.delete(id);
    await _db.execute('DELETE FROM projects WHERE uid = ${sqlText(id)}');
    revision.value++;
  }
}
