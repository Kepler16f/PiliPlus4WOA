// A moving media clock alone cannot establish that either output is healthy.
enum PlaybackFault { audio, video, presentation }

typedef FrameProgress = ({int submitted, int callbacks, int presented});

// A failed CDN can leave mpv buffering indefinitely without an error event.
// Time only uninterrupted stalls. Slow connections still advance the buffer.
class BufferingWatchdog {
  Duration? _since;
  Duration? _position;
  Duration? _buffer;

  void reset() => _since = null;

  bool stalled(Duration now, Duration position, Duration buffer) {
    final since = _since;
    if (since == null || position != _position || buffer != _buffer) {
      _position = position;
      _buffer = buffer;
      _since = now;
      return false;
    }
    return now - since >= const Duration(seconds: 20);
  }
}

class PlaybackHealth {
  Duration? _position;
  double? _audio;
  FrameProgress? _frames;
  int _audioMisses = 0;
  int _videoMisses = 0;
  int _presentationMisses = 0;

  void reset() {
    _position = null;
    _audio = null;
    _frames = null;
    _audioMisses = _videoMisses = _presentationMisses = 0;
  }

  // Sample at two-second intervals. Ignore startup, seeking and buffering.
  PlaybackFault? sample({
    required Duration position,
    required double? audio,
    required FrameProgress? frames,
    required bool visible,
  }) {
    final previous = _position;
    final last = _frames;
    final oldAudio = _audio;
    if (previous == null ||
        position <= previous ||
        position - previous > const Duration(seconds: 12)) {
      reset();
      _position = position;
      _audio = audio;
      _frames = visible ? frames : null;
      return null;
    }
    _position = position;
    if (audio != null) _audio = audio;
    _frames = visible ? frames : null;
    // Only monitor an audio clock that has actually been observed. A source
    // without an audio stream never establishes a baseline.
    _audioMisses = oldAudio != null && (audio == null || audio == oldAudio)
        ? _audioMisses + 1
        : 0;
    if (_audioMisses >= 3) return PlaybackFault.audio;

    if (!visible || frames == null || last == null) {
      _videoMisses = _presentationMisses = 0;
      return null;
    }
    final submitting = frames.submitted > last.submitted;
    final clockAdvancing = (audio != null && oldAudio != null)
        ? audio > oldAudio
        : (oldAudio == null && position > previous);
    _videoMisses = !submitting && clockAdvancing ? _videoMisses + 1 : 0;
    _presentationMisses = submitting && frames.presented == last.presented
        ? _presentationMisses + 1
        : 0;
    if (_videoMisses >= 3) return PlaybackFault.video;
    if (_presentationMisses >= 2) return PlaybackFault.presentation;
    return null;
  }
}
