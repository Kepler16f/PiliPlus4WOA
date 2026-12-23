// ignore_for_file: implementation_imports
import 'dart:ffi';

import 'package:media_kit/ffi/src/allocation.dart';
import 'package:media_kit/ffi/src/utf8.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as mp;
import 'package:media_kit/media_kit.dart';

import 'package:PiliPlus/utils/desktop/playback_health.dart';

/// A private reply queue keeps mpv reads off the UI thread and does not
/// consume media_kit's events. Only one audio timestamp may be outstanding.
class WindowsPlaybackProbe {
  static final _api = NativePlayer.mpv;
  final Pointer<mp.mpv_handle> _client;
  final _property = 'audio-pts'.toNativeUtf8();
  static final _read = _loadCounter();
  int _request = 0;
  bool _pending = false;

  static int Function(int)? _loadCounter() {
    try {
      return DynamicLibrary.open('media_kit_video_plugin.dll')
          .lookupFunction<Int64 Function(Int32), int Function(int)>(
            'PiliPlaybackCounter',
          );
    } catch (_) {
      return null;
    }
  }

  WindowsPlaybackProbe(NativePlayer player)
    : _client = _api.mpv_create_client(player.ctx, nullptr) {
    _requestAudioPts();
  }

  FrameProgress? frames() {
    final read = _read;
    if (read == null) return null;
    return (submitted: read(0), callbacks: read(1), presented: read(2));
  }

  int? deviceLost() {
    final read = _read;
    if (read == null) return null;
    return read(3);
  }

  void _requestAudioPts() {
    if (_client == nullptr || _pending) return;
    _pending =
        _api.mpv_get_property_async(
          _client,
          ++_request,
          _property,
          mp.mpv_format.MPV_FORMAT_DOUBLE,
        ) >=
        0;
  }

  ({bool sampled, double? pts}) poll() {
    double? pts;
    var sampled = false;
    if (_client == nullptr) return (sampled: false, pts: null);
    for (var i = 0; i < 32; i++) {
      final event = _api.mpv_wait_event(_client, 0).ref;
      if (event.event_id == mp.mpv_event_id.MPV_EVENT_NONE) break;
      if (event.event_id != mp.mpv_event_id.MPV_EVENT_GET_PROPERTY_REPLY ||
          event.reply_userdata != _request) {
        continue;
      }
      _pending = false;
      sampled = true;
      if (event.error >= 0 && event.data != nullptr) {
        final result = event.data.cast<mp.mpv_event_property>().ref;
        if (result.format == mp.mpv_format.MPV_FORMAT_DOUBLE &&
            result.data != nullptr) {
          final value = result.data.cast<Double>().value;
          if (value.isFinite) pts = value;
        }
      }
    }
    _requestAudioPts();
    return (sampled: sampled, pts: pts);
  }

  void dispose() {
    if (_client != nullptr) _api.mpv_destroy(_client);
    calloc.free(_property);
  }
}
