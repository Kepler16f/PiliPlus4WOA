import 'dart:async';
import 'dart:io' show Directory, File, FileSystemException, HttpClient;
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:audio_service_win/audio_service_win.dart';

typedef ThumbnailLoader = Future<Uint8List?> Function(
  String? artCacheFile,
  Uri? artUri,
);
typedef ThumbnailNormalizer = Future<Uint8List?> Function(Uint8List rawBytes);

/// Windows 平台系统媒体传输控件（SMTC / Windows 控制中心）后端实现。
class WindowsSmtcAudioService extends AudioServiceWin {
  WindowsSmtcAudioService({
    this.thumbnailLoader,
    ThumbnailNormalizer? thumbnailNormalizer,
    this.httpFallbackDelay = Duration.zero,
  }) : _thumbnailNormalizer =
           thumbnailNormalizer ?? defaultNormalizeThumbnailBytes;

  static const int _maxDirectImageBytes = 1500 * 1024;
  static const int _maxCachedThumbnails = 10;

  final ThumbnailLoader? thumbnailLoader;
  final ThumbnailNormalizer _thumbnailNormalizer;
  final Duration httpFallbackDelay;

  String? _currentMediaId;
  MediaItemMessage? _currentMediaItem;
  int _artworkRequestToken = 0;
  int _mediaRequestRevision = 0;
  bool _sessionActive = false;
  bool _sawNonIdleSinceMediaItem = false;
  String? _inFlightThumbKey;
  Future<void>? _pendingThumbnailFuture;
  final Map<String, File> _thumbnailCache = {};

  @visibleForTesting
  Future<void>? get pendingThumbnailFuture => _pendingThumbnailFuture;

  static bool isJpegOrPng(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return true;
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return true;
    }
    return false;
  }

  /// Windows SMTC (ShellExperienceHost) 不稳定/不支持直接解码 WebP 缩略图。
  /// 若原始图片是 JPEG/PNG 且体积适中则直传；否则（例如 B 站 @1q.webp）用引擎解码并转码为 PNG。
  static Future<Uint8List?> defaultNormalizeThumbnailBytes(
    Uint8List rawBytes,
  ) async {
    if (rawBytes.isEmpty) return null;
    if (isJpegOrPng(rawBytes) && rawBytes.length <= _maxDirectImageBytes) {
      return rawBytes;
    }
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        rawBytes,
        targetWidth: 512,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('WindowsSmtcAudioService transcode thumbnail error: $e');
      }
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  Future<Uint8List?> _defaultLoadRawThumbnail(
    String? artCacheFile,
    Uri? artUri,
  ) async {
    if (artCacheFile != null && artCacheFile.isNotEmpty) {
      try {
        final file = File(artCacheFile);
        if (file.existsSync()) {
          return await file.readAsBytes();
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('WindowsSmtcAudioService read artCacheFile error: $e');
        }
      }
    }

    if (artUri != null && artUri.isScheme('file')) {
      try {
        final file = File.fromUri(artUri);
        if (file.existsSync()) {
          return await file.readAsBytes();
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('WindowsSmtcAudioService read file artUri error: $e');
        }
      }
    }

    if (artUri != null &&
        (artUri.isScheme('http') || artUri.isScheme('https'))) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8);
      try {
        final request = await client.getUrl(artUri);
        request.headers.set('referer', 'https://www.bilibili.com/');
        request.headers.set(
          'user-agent',
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        );
        final response = await request.close().timeout(
          const Duration(seconds: 10),
        );
        if (response.statusCode == 200) {
          final builder = BytesBuilder(copy: false);
          await for (final chunk in response) {
            builder.add(chunk);
          }
          final bytes = builder.takeBytes();
          if (bytes.isNotEmpty) {
            return bytes;
          }
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint(
            'WindowsSmtcAudioService http thumbnail fallback error: $e',
          );
        }
      } finally {
        client.close(force: true);
      }
    }
    return null;
  }

  // audio_service_win reads local artwork asynchronously. Keep a bounded
  // cache of normalized images, with a unique path for every write.
  static Future<void> _discard(File file) async {
    try {
      await file.delete();
      await file.parent.delete();
    } on FileSystemException {
      // Windows can still hold a handle during a media transition.
    }
  }

  Future<void> _publish(MediaItemMessage item, File? cover) =>
      super.setMediaItem(
        SetMediaItemRequest(
          mediaItem: MediaItemMessage(
            id: item.id,
            title: item.title,
            artist: item.artist,
            album: item.album,
            duration: item.duration,
            artUri: cover?.uri,
          ),
        ),
      );

  static String? _resolveArtCacheFile(MediaItemMessage item) {
    String? artCacheFile = item.extras?['artCacheFile'] as String?;
    if (artCacheFile == null && item.artUri?.isScheme('file') == true) {
      try {
        artCacheFile = item.artUri!.toFilePath();
      } catch (_) {}
    }
    return artCacheFile;
  }

  static String? _resolveThumbCacheKey(
    MediaItemMessage item,
    String? artCacheFile,
  ) {
    return (item.artUri?.toString().isNotEmpty ?? false)
        ? item.artUri!.toString()
        : artCacheFile;
  }

  @override
  Future<void> setMediaItem(SetMediaItemRequest request) async {
    final item = request.mediaItem;
    final mediaChanged = _currentMediaId != item.id;
    final rev = ++_mediaRequestRevision;
    _currentMediaId = item.id;
    _currentMediaItem = item;
    if (mediaChanged || !_sessionActive) {
      _sessionActive = true;
      _sawNonIdleSinceMediaItem = false;
    }

    final artCacheFile = _resolveArtCacheFile(item);
    final cacheKey = _resolveThumbCacheKey(item, artCacheFile);
    final hasCacheKey = cacheKey != null && cacheKey.isNotEmpty;

    final cached = _thumbnailCache[cacheKey];
    await _publish(item, cached);
    if (_mediaRequestRevision != rev || _currentMediaId != item.id) return;
    if (cached != null || !hasCacheKey) {
      _artworkRequestToken++;
      _inFlightThumbKey = null;
      return;
    }

    final flightKey = '${item.id}|$cacheKey';
    final isLocalReady =
        (artCacheFile != null && artCacheFile.isNotEmpty) ||
        (item.artUri?.isScheme('file') ?? false);
    // If the exact same mediaId + cover is already downloading in flight (e.g.
    // preview metadata was refined by full video detail), do not abort and
    // restart the download unless this update brought a ready local cache file.
    if (!mediaChanged && _inFlightThumbKey == flightKey && !isLocalReady) {
      return;
    }

    final token = ++_artworkRequestToken;
    _inFlightThumbKey = flightKey;
    final future = _loadAndSendThumbnail(
      mediaId: item.id,
      artUri: item.artUri,
      artCacheFile: artCacheFile,
      cacheKey: cacheKey,
      flightKey: flightKey,
      token: token,
      isLocalReady: isLocalReady,
    );
    _pendingThumbnailFuture = future;
    unawaited(future);
  }

  Future<void> _loadAndSendThumbnail({
    required String mediaId,
    required Uri? artUri,
    required String? artCacheFile,
    required String cacheKey,
    required String flightKey,
    required int token,
    required bool isLocalReady,
  }) async {
    try {
      if (!isLocalReady && httpFallbackDelay > Duration.zero) {
        await Future<void>.delayed(httpFallbackDelay);
        if (token != _artworkRequestToken || _currentMediaId != mediaId) {
          return;
        }
      }

      final rawBytes = thumbnailLoader != null
          ? await thumbnailLoader!(artCacheFile, artUri)
          : await _defaultLoadRawThumbnail(artCacheFile, artUri);
      if (rawBytes == null ||
          rawBytes.isEmpty ||
          token != _artworkRequestToken ||
          _currentMediaId != mediaId) {
        return;
      }

      final normalized = await _thumbnailNormalizer(rawBytes);
      if (normalized == null ||
          normalized.isEmpty ||
          token != _artworkRequestToken ||
          _currentMediaId != mediaId) {
        return;
      }

      final dir = await Directory.systemTemp.createTemp('piliplus-smtc-');
      final file = File.fromUri(
        dir.uri.resolve(normalized.first == 0xff ? 'cover.jpg' : 'cover.png'),
      );
      try {
        await file.writeAsBytes(normalized);
      } catch (_) {
        await _discard(file);
        rethrow;
      }
      final latest = _currentMediaItem;
      if (token != _artworkRequestToken ||
          latest == null ||
          latest.id != mediaId ||
          _resolveThumbCacheKey(latest, _resolveArtCacheFile(latest)) !=
              cacheKey) {
        await _discard(file);
        return;
      }
      _thumbnailCache[cacheKey] = file;
      if (_thumbnailCache.length > _maxCachedThumbnails) {
        unawaited(
          _discard(_thumbnailCache.remove(_thumbnailCache.keys.first)!),
        );
      }
      await _publish(latest, file);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('WindowsSmtcAudioService setThumbnail error: $e');
      }
    } finally {
      if (_inFlightThumbKey == flightKey && token == _artworkRequestToken) {
        _inFlightThumbKey = null;
      }
    }
  }

  @override
  Future<void> setState(SetStateRequest request) async {
    final state = request.state;
    if (state.processingState == AudioProcessingStateMessage.idle) {
      // Only let `idle` deactivate the session if this item already reached a
      // non-idle state; otherwise an async `idle` from the previous `clear()`
      // would tear down a newly started video's SMTC metadata.
      if (_sawNonIdleSinceMediaItem) {
        _sessionActive = false;
      }
    } else {
      _sessionActive = true;
      _sawNonIdleSinceMediaItem = true;
    }
    if (state.processingState == AudioProcessingStateMessage.idle) return;
    // Our handler reports skip availability through systemActions. The
    // Windows plugin expects both actions in the controls list instead.
    final controls = [...state.controls];
    for (final action in [
      MediaActionMessage.skipToPrevious,
      MediaActionMessage.skipToNext,
    ]) {
      if (state.systemActions.contains(action) &&
          !controls.any((c) => c.action == action)) {
        controls.add(
          MediaControlMessage(
            androidIcon: '',
            label: action.name,
            action: action,
          ),
        );
      }
    }
    await super.setState(
      SetStateRequest(
        state: PlaybackStateMessage(
          processingState: state.processingState,
          playing: state.playing,
          controls: controls,
          systemActions: state.systemActions,
          updatePosition: state.updatePosition,
          updateTime: state.updateTime,
          speed: state.speed,
        ),
      ),
    );
  }

  @override
  Future<void> stopService(StopServiceRequest request) async {
    // Guard against AudioService._observePlaybackState() emitting a delayed
    // _stop() after a new video has already started and called setMediaItem().
    if (_sessionActive && _currentMediaId != null) {
      return;
    }
    _sessionActive = false;
    _sawNonIdleSinceMediaItem = false;
    _currentMediaId = null;
    _currentMediaItem = null;
    _inFlightThumbKey = null;
    _mediaRequestRevision++;
    _artworkRequestToken++;
    final files = _thumbnailCache.values.toList();
    _thumbnailCache.clear();
    await super.stopService(request);
    await Future.wait(files.map(_discard));
  }
}
