import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../core/api/gawago_api.dart';
import '../../core/config/api_config.dart';
import '../../core/storage/session_storage.dart';
import '../../core/theme/gawago_colors.dart';

/// A video served by a permission-checked API route (a completion proof or
/// complaint evidence), played in place as the website's AuthVideo does. The
/// bearer token goes only to the configured API: the file's URL is turned
/// into a path on it first (GawaGoApi.apiPath). The video loads when it is
/// first played, so a list of jobs doesn't download every clip.
class AuthVideoPlayer extends StatefulWidget {
  const AuthVideoPlayer({
    super.key,
    required this.url,
    this.maxWidth = 320,
    this.alignment = Alignment.centerLeft,
  });

  final String url;
  final double maxWidth;

  /// Where the player sits in a wider space (the job cards center it, as the
  /// web's inline video is).
  final AlignmentGeometry alignment;

  @override
  State<AuthVideoPlayer> createState() => _AuthVideoPlayerState();
}

class _AuthVideoPlayerState extends State<AuthVideoPlayer> {
  VideoPlayerController? _controller;
  bool _loading = false;
  bool _failed = false;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_loading) return;
    final existing = _controller;
    if (existing != null) {
      existing.value.isPlaying ? existing.pause() : existing.play();
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    final path = GawaGoApi.apiPath(widget.url);
    final normalized = path.startsWith('/') ? path : '/$path';
    final token = SessionStorage.accessToken;
    final controller = VideoPlayerController.networkUrl(
      Uri.parse('${ApiConfig.baseUrl}$normalized'),
      httpHeaders: {
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );
    try {
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      controller.addListener(_onTick);
      setState(() {
        _controller = controller;
        _loading = false;
      });
      await controller.play();
    } catch (_) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const Text(
        "The video can't be opened right now.",
        style: TextStyle(color: GawaGoColors.textMuted, fontSize: 12.5),
      );
    }
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    final aspect = ready && controller.value.aspectRatio > 0
        ? controller.value.aspectRatio
        : 16 / 9;
    final playing = ready && controller.value.isPlaying;
    return Align(
      alignment: widget.alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        child: Semantics(
          button: true,
          label: playing ? 'Pause video' : 'Play video',
          child: GestureDetector(
            onTap: _start,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: ColoredBox(
                color: Colors.black,
                child: AspectRatio(
                  aspectRatio: aspect,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (ready) Positioned.fill(child: VideoPlayer(controller)),
                      if (_loading)
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      else if (!playing)
                        Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(
                            color: Color(0x99000000),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 34,
                          ),
                        ),
                      if (ready)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: VideoProgressIndicator(
                            controller,
                            allowScrubbing: true,
                            padding: const EdgeInsets.only(top: 6),
                            colors: const VideoProgressColors(
                              playedColor: GawaGoColors.primary,
                              bufferedColor: Color(0x66FFFFFF),
                              backgroundColor: Color(0x33FFFFFF),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
