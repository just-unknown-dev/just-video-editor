import 'package:flutter/material.dart' hide Clip;
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

import '../../../app/services.dart';
import '../../../app/theme.dart';
import '../../../media/proxy_library.dart';
import '../../../widgets/thumbnail_image.dart';
import '../editor_controller.dart';

/// Desktop media pool: everything imported into the project.
class MediaBin extends StatelessWidget {
  const MediaBin({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text('Media', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                tooltip: 'Import video or images',
                onPressed: () => controller.importMedia(MediaPickRequest.visual),
                icon: const Icon(Icons.add_photo_alternate_outlined),
              ),
              IconButton(
                tooltip: 'Import audio',
                onPressed: () => controller.importMedia(MediaPickRequest.audioOnly),
                icon: const Icon(Icons.library_music_outlined),
              ),
            ],
          ),
        ),
        Expanded(
          child: SignalBuilder<Project>(
            signal: controller.project,
            builder: (context, project, _) {
              final assets = project.assets.values.toList();
              if (assets.isEmpty) {
                return const Center(
                  child: Text('Imported media shows up here', style: TextStyle(color: Palette.textMuted)),
                );
              }
              return GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 120,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.85,
                ),
                itemCount: assets.length,
                itemBuilder: (context, i) => _AssetTile(asset: assets[i], controller: controller),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({required this.asset, required this.controller});

  final MediaAsset asset;
  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${asset.name}\nTap: add at playhead · Long-press: add as overlay',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => controller.addAssets([asset]),
        onLongPress: asset.kind.isVisual ? () => controller.addAssets([asset], asOverlay: true) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (asset.kind.isVisual)
                      ThumbnailImage(uri: asset.uri, timeUs: 0, maxSize: 240)
                    else
                      const ColoredBox(
                        color: Palette.audioClip,
                        child: Icon(Icons.graphic_eq, color: Palette.audioWave, size: 32),
                      ),
                    if (asset.isHdr)
                      Positioned(
                        left: 4,
                        top: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(color: Palette.accent, borderRadius: BorderRadius.circular(4)),
                          child: const Text('HDR', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    if (asset.kind == MediaKind.video) _ProxyBadge(asset: asset),
                    if (!asset.isStill)
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                          child: Text(formatClock(asset.durationUs), style: const TextStyle(fontSize: 10)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(asset.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

/// Shows that a video has an editing proxy (or that one is being made).
class _ProxyBadge extends StatelessWidget {
  const _ProxyBadge({required this.asset});

  final MediaAsset asset;

  @override
  Widget build(BuildContext context) {
    final proxies = service<ProxyLibrary>();
    return ListenableBuilder(
      listenable: Listenable.merge([proxies.ready, proxies.making, proxies.enabled]),
      builder: (context, _) {
        final making = proxies.making.value[asset.uri];
        final ready = proxies.ready.value.containsKey(asset.uri);
        if (making == null && !(ready && proxies.enabled.value)) return const SizedBox.shrink();
        return Positioned(
          right: 4,
          top: 4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)),
            child: Text(
              making != null ? 'PROXY ${(making * 100).round()}%' : 'PROXY',
              style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700),
            ),
          ),
        );
      },
    );
  }
}
