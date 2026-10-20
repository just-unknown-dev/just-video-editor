import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:just_storage/just_storage.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

import 'proxy_files_io.dart' if (dart.library.js_interop) 'proxy_files_web.dart' as files;

/// Editing proxies of large videos, shared by every project on this device.
///
/// Proxies are local caches, so they live here rather than in projects:
/// undo never loses them and bundles never carry them. Previews use them
/// while [enabled]; exports always read the originals.
class ProxyLibrary {
  ProxyLibrary._(this._engine, this._storage);

  static Future<ProxyLibrary> open(VideoEngine engine) async {
    final library = ProxyLibrary._(engine, await JustStorage.standard());
    await library._load();
    return library;
  }

  final VideoEngine _engine;
  final JustStandardStorage _storage;

  /// Short side of new proxies.
  static const shortSide = 540;

  /// Whether previews play proxies (and new large videos get one).
  final ValueNotifier<bool> enabled = ValueNotifier(false);

  /// Source URI → proxy URI, for every finished proxy.
  final ValueNotifier<Map<String, String>> ready = ValueNotifier(const {});

  /// Source URI → progress of proxies being made (queued ones at 0).
  final ValueNotifier<Map<String, double>> making = ValueNotifier(const {});

  final Queue<String> _queue = Queue();
  ExportJob? _job;

  /// The proxies previews should use right now.
  Map<String, String> get active => enabled.value ? ready.value : const {};

  /// Videos with a short side above 720 px benefit from a proxy.
  static bool worthProxy(MediaAsset a) =>
      a.kind == MediaKind.video && (a.displayWidth < a.displayHeight ? a.displayWidth : a.displayHeight) > 720;

  Future<void> _load() async {
    enabled.value = (await _storage.read('proxies.enabled')) == 'true';
    try {
      final stored = (jsonDecode(await _storage.read('proxies.ready') ?? '{}') as Map).cast<String, String>();
      // Drop proxies whose files were cleared.
      final existing = <String, String>{};
      for (final e in stored.entries) {
        if (await files.exists(e.value)) existing[e.key] = e.value;
      }
      ready.value = existing;
    } on FormatException {
      ready.value = const {};
    }
    enabled.addListener(() => _storage.write('proxies.enabled', '${enabled.value}'));
    ready.addListener(() => _storage.write('proxies.ready', jsonEncode(ready.value)));
  }

  /// Queues proxies for those of [assets] that need one.
  void request(Iterable<MediaAsset> assets, {bool force = false}) {
    var added = false;
    for (final a in assets) {
      if (a.kind != MediaKind.video || (!force && !worthProxy(a))) continue;
      if (ready.value.containsKey(a.uri) || making.value.containsKey(a.uri)) continue;
      _queue.add(a.uri);
      making.value = {...making.value, a.uri: 0};
      added = true;
    }
    if (added) unawaited(_next());
  }

  /// Deletes the proxy of [uri] (or stops making it).
  Future<void> remove(String uri) async {
    if (_queue.remove(uri)) making.value = {...making.value}..remove(uri);
    final proxy = ready.value[uri];
    if (proxy != null) {
      ready.value = {...ready.value}..remove(uri);
      await files.delete(proxy);
    }
  }

  Future<void> _next() async {
    if (_job != null || _queue.isEmpty) return;
    final uri = _queue.removeFirst();
    try {
      final job = _job = await _engine.makeProxy(uri, shortSide: shortSide);
      void onStatus() {
        final s = job.status.value;
        if (s.state == ExportState.running && making.value.containsKey(uri)) {
          making.value = {...making.value, uri: s.progress};
        }
      }

      job.status.addListener(onStatus);
      final result = await job.done;
      job.status.removeListener(onStatus);
      if (result.state == ExportState.completed && result.path != null) {
        ready.value = {...ready.value, uri: mediaUriOfPath(result.path!)};
      } else if (result.state == ExportState.failed) {
        debugPrint('Proxy for $uri failed: ${result.error}');
      }
    } on VideoEngineException catch (e) {
      debugPrint('Proxy for $uri failed: ${e.message}');
    } finally {
      _job = null;
      making.value = {...making.value}..remove(uri);
    }
    await _next();
  }
}
