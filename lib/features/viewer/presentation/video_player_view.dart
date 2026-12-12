import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/utils/date_formatters.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

class VideoPlayerView extends StatefulWidget {
  const VideoPlayerView({
    super.key,
    required this.asset,
    required this.showControls,
    required this.onToggleControls,
  });

  final AssetEntity asset;
  final bool showControls;
  final VoidCallback onToggleControls;

  @override
  State<VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends State<VideoPlayerView> {
  VideoPlayerController? _controller;
  bool _loading = true;
  String? _error;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      final File? file = await widget.asset.file;
      if (!mounted) return;
      if (file == null || !await file.exists()) {
        setState(() {
          _loading = false;
          _error = 'No se pudo acceder al archivo de video.';
        });
        return;
      }

      final controller = VideoPlayerController.file(file);
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      await controller.play();
      controller.addListener(_onVideoTick);
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorMessage(
          e,
          fallback: 'No se pudo reproducir este video.',
        );
      });
    }
  }

  void _onVideoTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final c = _controller;
    if (c != null) {
      c.removeListener(_onVideoTick);
      c.dispose();
    }
    super.dispose();
  }

  void _togglePlayPause() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      c.pause();
    } else {
      c.play();
    }
  }

  void _toggleMute() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final nextMuted = !_muted;
    c.setVolume(nextMuted ? 0.0 : 1.0);
    setState(() => _muted = nextMuted);
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onToggleControls,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_loading)
            const Center(
              child: CupertinoActivityIndicator(color: Color(0xFFFFFFFF)),
            )
          else if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF8E8E93),
                    fontSize: 14,
                  ),
                ),
              ),
            )
          else if (c != null && c.value.isInitialized)
            Center(
              child: AspectRatio(
                aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 1,
                child: VideoPlayer(c),
              ),
            ),
          if (c != null && c.value.isInitialized)
            AnimatedOpacity(
              opacity: widget.showControls ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !widget.showControls,
                child: Stack(
                  children: [
                    Center(
                      child: GestureDetector(
                        onTap: _togglePlayPause,
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: const Color(0x991C1C1E),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF2C2C2E),
                              width: 0.5,
                            ),
                          ),
                          child: Icon(
                            c.value.isPlaying
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            size: 28,
                            color: const Color(0xFFFFFFFF),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 92,
                      child: SafeArea(
                        top: false,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xB3121212),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: const Color(0xFF2C2C2E),
                              width: 0.5,
                            ),
                          ),
                          child: Row(
                            children: [
                              Text(
                                formatVideoDuration(c.value.position),
                                style: const TextStyle(
                                  color: Color(0xFFFFFFFF),
                                  fontSize: 12,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 6,
                                    ),
                                    overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 12,
                                    ),
                                  ),
                                  child: Slider(
                                    value: c.value.position.inMilliseconds
                                        .clamp(
                                          0,
                                          c.value.duration.inMilliseconds > 0
                                              ? c.value.duration.inMilliseconds
                                              : 1,
                                        )
                                        .toDouble(),
                                    min: 0,
                                    max: (c.value.duration.inMilliseconds > 0
                                            ? c.value.duration.inMilliseconds
                                            : 1)
                                        .toDouble(),
                                    activeColor: const Color(0xFFFFFFFF),
                                    inactiveColor: const Color(0xFF2C2C2E),
                                    onChanged: (ms) {
                                      c.seekTo(
                                        Duration(milliseconds: ms.round()),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              Text(
                                formatVideoDuration(c.value.duration),
                                style: const TextStyle(
                                  color: Color(0xFF8E8E93),
                                  fontSize: 12,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: _toggleMute,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    _muted
                                        ? CupertinoIcons.volume_off
                                        : CupertinoIcons.volume_up,
                                    size: 18,
                                    color: const Color(0xFFFFFFFF),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
