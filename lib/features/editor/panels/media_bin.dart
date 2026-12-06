import 'package:flutter/gestures.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/services.dart';
import '../../../app/theme.dart';
import '../../../media/proxy_library.dart';
import '../../../widgets/editor_panel.dart';
import '../../../widgets/thumbnail_image.dart';
import '../editor_controller.dart';

/// Header buttons of the Project panel.
List<Widget> mediaBinActions(EditorController controller) => [
  PanelIconButton(
    icon: Icons.add_photo_alternate_outlined,
    tooltip: 'Import media (video, pictures or sound)',
    onPressed: () => controller.importMedia(MediaPickRequest.all),
  ),
  PanelIconButton(
    icon: Icons.library_music_outlined,
    tooltip: 'Import audio',
    onPressed: () => controller.importMedia(MediaPickRequest.audioOnly),
  ),
];

/// Premiere's Project panel: everything imported into the project. Click
/// selects, double-click opens in the Source monitor, the menu (right-click
/// or long-press) inserts, overwrites or adds as an overlay.
class MediaBin extends StatefulWidget {
  const MediaBin({super.key, required this.controller, this.onOpenSource});

  final EditorController controller;

  /// Called after an item opens in the Source monitor.
  final VoidCallback? onOpenSource;

  @override
  State<MediaBin> createState() => _MediaBinState();
}

class _MediaBinState extends State<MediaBin> {
  String? _selected;

  EditorController get c => widget.controller;

  void _open(MediaAsset asset) {
    setState(() => _selected = asset.id);
    c.openInSource(asset);
    widget.onOpenSource?.call();
  }

  Future<void> _menu(MediaAsset asset, Offset at) async {
    setState(() => _selected = asset.id);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        const PopupMenuItem(value: 'source', child: Text('Open in Source monitor')),
        const PopupMenuItem(value: 'insert', child: Text('Insert at playhead')),
        const PopupMenuItem(value: 'overwrite', child: Text('Overwrite at playhead')),
        if (asset.kind.isVisual) const PopupMenuItem(value: 'overlay', child: Text('Add as overlay')),
      ],
    );
    switch (choice) {
      case 'source':
        _open(asset);
      case 'insert':
        c.editAsset(asset, SourceEditMode.insert);
      case 'overwrite':
        c.editAsset(asset, SourceEditMode.overwrite);
      case 'overlay':
        c.addAssets([asset], asOverlay: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<Project>(
      signal: c.project,
      builder: (context, project, _) {
        final assets = project.assets.values.toList();
        if (assets.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.perm_media_outlined, size: 30, color: Palette.textFaint),
                  const SizedBox(height: 10),
                  Text('Import media to start', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => c.importMedia(MediaPickRequest.all),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Import'),
                  ),
                ],
              ),
            ),
          );
        }
        return GridView.builder(
          padding: const EdgeInsets.all(10),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 132,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.92,
          ),
          itemCount: assets.length,
          itemBuilder: (context, i) {
            final asset = assets[i];
            return _AssetTile(
              asset: asset,
              selected: asset.id == _selected,
              onTap: () => setState(() => _selected = asset.id),
              onDoubleTap: () => _open(asset),
              onMenu: (at) => _menu(asset, at),
              onAdd: () => c.addAssets([asset]),
            );
          },
        );
      },
    );
  }
}

class _AssetTile extends StatefulWidget {
  const _AssetTile({
    required this.asset,
    required this.selected,
    required this.onTap,
    required this.onDoubleTap,
    required this.onMenu,
    required this.onAdd,
  });

  final MediaAsset asset;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final ValueChanged<Offset> onMenu;
  final VoidCallback onAdd;

  @override
  State<_AssetTile> createState() => _AssetTileState();
}

class _AssetTileState extends State<_AssetTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final asset = widget.asset;
    final text = Theme.of(context).textTheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.mouse && e.buttons == kSecondaryButton) widget.onMenu(e.position);
        },
        child: GestureDetector(
          onTap: widget.onTap,
          onDoubleTap: widget.onDoubleTap,
          onLongPressStart: (d) => widget.onMenu(d.globalPosition),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: widget.selected
                          ? Palette.accent
                          : _hover
                          ? Palette.outlineStrong
                          : Palette.outline,
                      width: widget.selected ? 2 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (asset.kind.isVisual)
                          ThumbnailImage(uri: asset.uri, timeUs: 0, maxSize: 240)
                        else
                          ColoredBox(
                            color: Palette.audioClip,
                            child: Icon(Icons.graphic_eq, color: Palette.audioWave, size: 30),
                          ),
                        Positioned(left: 4, top: 4, child: _KindIcon(asset: asset)),
                        if (asset.isHdr) const Positioned(left: 26, top: 4, child: _Tag('HDR', accent: true)),
                        if (asset.kind == MediaKind.video) _ProxyBadge(asset: asset),
                        if (!asset.isStill) Positioned(right: 4, bottom: 4, child: _Tag(formatClock(asset.durationUs))),
                        if (_hover)
                          Positioned(
                            left: 4,
                            bottom: 4,
                            child: Tooltip(
                              message: 'Add at playhead',
                              child: Material(
                                color: Palette.accent,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: widget.onAdd,
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(Icons.add, size: 16, color: Palette.onAccent),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                asset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelMedium?.copyWith(color: widget.selected ? Palette.accentText : Palette.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KindIcon extends StatelessWidget {
  const _KindIcon({required this.asset});

  final MediaAsset asset;

  @override
  Widget build(BuildContext context) {
    final icon = switch (asset.kind) {
      MediaKind.audio => Icons.music_note,
      MediaKind.image => Icons.image_outlined,
      _ => Icons.movie_outlined,
    };
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
      child: Icon(icon, size: 12, color: Colors.white),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.accent = false});

  final String text;
  final bool accent;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    decoration: BoxDecoration(
      color: accent ? Palette.accent : Colors.black.withValues(alpha: 0.62),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: accent ? Palette.onAccent : Colors.white,
        fontFeatures: tabularFigures,
      ),
    ),
  );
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
        return Positioned(right: 4, top: 4, child: _Tag(making != null ? 'Proxy ${(making * 100).round()}%' : 'Proxy'));
      },
    );
  }
}
