import 'package:PiliPlus/utils/desktop/playback_health.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only uninterrupted buffering without progress triggers a retry', () {
    final watchdog = BufferingWatchdog();
    bool tick(int time, int position, int buffer) => watchdog.stalled(
      Duration(seconds: time),
      Duration(seconds: position),
      Duration(seconds: buffer),
    );

    expect(tick(0, 0, 0), isFalse);
    expect(tick(19, 0, 0), isFalse);
    expect(tick(20, 0, 1), isFalse);
    expect(tick(39, 1, 1), isFalse);
    expect(tick(59, 1, 1), isTrue);
    watchdog.reset();
    expect(tick(120, 1, 1), isFalse);
    expect(tick(140, 1, 1), isTrue);
  });

  late PlaybackHealth health;
  setUp(() => health = PlaybackHealth());

  PlaybackFault? tick(
    int i, {
    int? sent,
    int? shown,
    double? audio,
    bool visible = true,
    bool silent = false,
  }) => health.sample(
    position: Duration(seconds: i * 2),
    audio: silent ? null : audio ?? i.toDouble(),
    frames: (submitted: sent ?? i, callbacks: i, presented: shown ?? i),
    visible: visible,
  );

  test('advancing audio and stalled video require three missed intervals', () {
    for (var i = 1; i < 4; i++) {
      expect(tick(i, sent: 1, shown: 1), isNull);
    }
    expect(tick(4, sent: 1, shown: 1), PlaybackFault.video);
  });
  test('lost audio clock and frozen audio clock are detected', () {
    for (final lost in [true, false]) {
      health.reset();
      tick(1);
      tick(2, audio: 1, silent: lost);
      tick(3, audio: 1, silent: lost);
      expect(tick(4, audio: 1, silent: lost), PlaybackFault.audio);
    }
  });
  test('hidden windows do not need video frames but still need audio', () {
    for (var i = 1; i <= 9; i++) {
      expect(tick(i, visible: false, sent: 1, shown: 1), isNull);
    }
    expect(tick(10, sent: 1, shown: 1), isNull);
    for (var i = 11; i <= 12; i++) {
      expect(tick(i, visible: false, audio: 10), isNull);
    }
    expect(tick(13, visible: false, audio: 10), PlaybackFault.audio);
  });
  test('presentation failure is separate from decoder failure', () {
    tick(1);
    expect(tick(2, shown: 1), isNull);
    expect(tick(3, shown: 1), PlaybackFault.presentation);
  });
  test('silent sources, startup and pauses do not trigger recovery', () {
    for (var i = 1; i < 20; i++) {
      expect(tick(i, silent: true), isNull);
      expect(tick(i, silent: true), isNull);
    }
  });
  test('first-launch zero submitted frames and silent stalled video trigger video fault', () {
    // First video in process where global submitted counter is still 0 while audio plays.
    for (var i = 1; i < 4; i++) {
      expect(tick(i, sent: 0, shown: 0), isNull);
    }
    expect(tick(4, sent: 0, shown: 0), PlaybackFault.video);

    // Silent / unavailable audio-pts source whose position advances while video stalls.
    health.reset();
    for (var i = 1; i < 4; i++) {
      expect(tick(i, sent: 1, shown: 1, silent: true), isNull);
    }
    expect(tick(4, sent: 1, shown: 1, silent: true), PlaybackFault.video);
  });
  test('reset, backward seek and progress break a stall streak', () {
    tick(1);
    tick(2, sent: 1);
    tick(3, sent: 1);
    health.reset();
    expect(tick(4, sent: 1), isNull);
    expect(tick(5, sent: 1), isNull);
    expect(tick(2, sent: 1), isNull);
    expect(tick(3, sent: 2), isNull);
    expect(tick(4, sent: 2), isNull);
    expect(tick(5, sent: 2), isNull);
    expect(tick(6, sent: 3), isNull);
  });
}
