import 'package:just_di/just_di.dart';
import 'package:just_video_engine/just_video_engine.dart';

import '../ai/model_store.dart';
import '../data/app_settings.dart';
import '../data/project_bundles.dart';
import '../data/project_repository.dart';
import '../features/editor/shortcuts/editor_input.dart';
import '../media/graphics_rasterizer.dart';
import '../media/image_store.dart';
import '../media/look_library.dart';
import '../media/proxy_library.dart';
import '../media/sound_library.dart';
import '../media/thumbnail_cache.dart';
import '../media/waveform_cache.dart';
import '../media/waveform_store.dart';

/// Registers app-wide services with just_di.
Future<void> registerServices() async {
  final engine = VideoEngine.create();
  JustDi.registerSingleton<VideoEngine>(engine);
  JustDi.registerSingleton<ThumbnailCache>(ThumbnailCache(engine));
  JustDi.registerSingleton<WaveformCache>(WaveformCache(engine, WaveformStore.open()));
  JustDi.registerSingleton<GraphicsRasterizer>(GraphicsRasterizer(await ImageStore.open()));
  JustDi.registerLazySingleton<SoundLibrary>(SoundLibrary.new);
  JustDi.registerSingleton<ProjectRepository>(await ProjectRepository.open());
  JustDi.registerSingleton<ProjectBundles>(ProjectBundles(engine));
  final settings = await AppSettings.open();
  JustDi.registerSingleton<AppSettings>(settings);
  JustDi.registerSingleton<LookLibrary>(LookLibrary(engine, settings));
  JustDi.registerSingleton<ProxyLibrary>(await ProxyLibrary.open(engine));
  JustDi.registerSingleton<EditorInput>(await EditorInput.open());
  JustDi.registerSingleton<ModelStore>(await ModelStore.open(engine));
}

T service<T extends Object>() => JustDi.get<T>();
