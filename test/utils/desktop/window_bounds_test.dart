import 'dart:ui' show Offset, Rect, Size;

import 'package:PiliPlus/utils/desktop/window_bounds.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('fitWindowSizeToWorkArea', () {
    test('keeps a size that already fits', () {
      expect(
        fitWindowSizeToWorkArea(const Size(800, 600), const Rect.fromLTWH(0, 0, 1024, 640)),
        const Size(800, 600),
      );
    });

    test('shrinks a size larger than the work area', () {
      expect(
        fitWindowSizeToWorkArea(const Size(1180, 720), const Rect.fromLTWH(0, 0, 1024, 640)),
        const Size(1024, 640),
      );
    });
  });

  group('fitMinSizeToWorkArea', () {
    test('keeps the default minimum size on a large screen', () {
      expect(
        fitMinSizeToWorkArea(const Size(400, 720), const Rect.fromLTWH(0, 0, 1920, 1080)),
        const Size(400, 720),
      );
    });

    test('clamps the minimum height on a short screen', () {
      expect(
        fitMinSizeToWorkArea(const Size(400, 720), const Rect.fromLTWH(0, 0, 1024, 640)),
        const Size(400, 640),
      );
    });
  });

  group('calcWindowOffset', () {
    test('keeps a saved position that is still visible', () {
      expect(
        calcWindowOffset(
          windowSize: const Size(800, 600),
          workArea: const Rect.fromLTWH(0, 0, 1024, 640),
          savedPosition: const Offset(100, 100),
        ),
        const Offset(100, 100),
      );
    });

    test('recenters a saved position outside the work area', () {
      expect(
        calcWindowOffset(
          windowSize: const Size(800, 600),
          workArea: const Rect.fromLTWH(0, 0, 1024, 640),
          savedPosition: const Offset(2000, 2000),
        ),
        const Offset(112, 20),
      );
    });

    test('recenters a saved position that is only barely visible', () {
      // 只剩 20px 露在工作区内（小于 kWindowKeepVisible）时视为失效。
      expect(
        calcWindowOffset(
          windowSize: const Size(800, 600),
          workArea: const Rect.fromLTWH(0, 0, 1024, 640),
          savedPosition: const Offset(1004, 320),
        ),
        const Offset(112, 20),
      );
    });

    test('respects a work area with a non-zero origin', () {
      expect(
        calcWindowOffset(
          windowSize: const Size(800, 600),
          workArea: const Rect.fromLTWH(-1920, 100, 1024, 640),
        ),
        const Offset(-1808, 120),
      );
    });
  });

  group('calcWindowBounds', () {
    test('clamps both size and position into the work area', () {
      final bounds = calcWindowBounds(
        windowSize: const Size(1180, 720),
        workArea: const Rect.fromLTWH(0, 0, 1024, 640),
      );
      expect(bounds.size, const Size(1024, 640));
      expect(bounds.topLeft, Offset.zero);
    });
  });

  group('Windows PiP', () {
    Rect pip(Rect area, double ratio, [Rect? saved, Size? previousTarget]) {
      final sizes = windowsPipSizes(area, ratio);
      return calcPipBounds(
        targetSize: sizes.target,
        minSize: sizes.minimum,
        aspectRatio: ratio,
        workArea: area,
        savedPipBounds: saved,
        previousTargetSize: previousTarget,
      );
    }

    const desktop = Rect.fromLTWH(0, 0, 1920, 1080);
    test('stream changes never mix dimensions from different sources', () {
      expect(
        pipAspectRatio(
          displayWidth: 1,
          displayHeight: 1080,
          playerWidth: 3840,
          playerHeight: 0,
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
        16 / 9,
      );
      expect(pipAspectRatio(playerWidth: 4, playerHeight: 1080), 16 / 9);
      expect(pipAspectRatio(sourceWidth: 1, sourceHeight: 1), 16 / 9);
      expect(
        pipAspectRatio(displayWidth: 1920, displayHeight: 1080, rotation: 90),
        9 / 16,
      );
    });

    test('detects a collapsed native window without fighting DPI rounding', () {
      const requested = Size(768, 432);
      expect(pipWindowUndersized(const Size(384, 216), requested), isTrue);
      expect(pipWindowUndersized(const Size(768, 25), requested), isTrue);
      expect(pipWindowUndersized(const Size(767.5, 432), requested), isFalse);
    });

    test('minimized and off-screen snapshots do not shrink the next PiP', () {
      const area = Rect.fromLTWH(0, 0, 1280, 776);
      for (final stale in [
        const Rect.fromLTWH(-16000, -16000, 157, 25),
        const Rect.fromLTWH(-16000, -16000, 320, 180),
        const Rect.fromLTWH(50, 50, 1, 1),
      ]) {
        expect(pip(area, 16 / 9, stale), pip(area, 16 / 9));
      }
    });

    test('repeated automatic restores cannot compound DPI scaling', () {
      const panel = Rect.fromLTWH(0, 0, 1280, 776);
      Rect? last;
      for (var i = 0; i < 40; i++) {
        final area = i.isEven ? panel : desktop;
        final ratio = i % 3 == 0 ? 9 / 16 : 16 / 9;
        final next = pip(area, ratio, last, last?.size);
        expect(next.size, pip(area, ratio).size);
        expect(next.left, greaterThanOrEqualTo(area.left));
        expect(next.top, greaterThanOrEqualTo(area.top));
        expect(next.right, lessThanOrEqualTo(area.right));
        expect(next.bottom, lessThanOrEqualTo(area.bottom));
        last = next;
      }
    });

    test('validWorkArea rejects zero, tiny, and non-finite rectangles', () {
      expect(validWorkArea(null), isNull);
      expect(validWorkArea(Rect.zero), isNull);
      expect(validWorkArea(const Rect.fromLTWH(0, 0, 118, 31)), isNull);
      expect(validWorkArea(const Rect.fromLTWH(0, 0, 200, 100)), isNull);
      expect(validWorkArea(const Rect.fromLTWH(0, 0, double.infinity, 776)), isNull);
      expect(validWorkArea(const Rect.fromLTWH(double.nan, 0, 1280, 776)), isNull);
      expect(validWorkArea(const Rect.fromLTWH(0, 0, 1280, 776)), isNotNull);
      expect(validWorkArea(const Rect.fromLTWH(-1280, 0, 1280, 776)), isNotNull);
    });

    test('zero workArea never collapses windowsPipSizes to Size.zero', () {
      final sizes = windowsPipSizes(Rect.zero, 16 / 9);
      expect(sizes.target.width, closeTo(640, 0.01));
      expect(sizes.target.height, closeTo(360, 0.01));
      expect(sizes.minimum.height, closeTo(160, 0.01));
      expect(sizes.minimum.width, closeTo(160 * 16 / 9, 0.01));
    });

    test('200% scaled 2560×1600 panel uses the logical work area once', () {
      const area = Rect.fromLTWH(0, 0, 1280, 776);
      final bounds = pip(area, 16 / 9);
      expect(bounds.width, closeTo(640, 0.01));
      expect(bounds.height, closeTo(360, 0.01));
      expect(pip(area, 16 / 9, bounds, bounds.size), bounds);
      final portrait = pip(area, 9 / 16);
      expect(portrait.height, closeTo(388, 0.01));
      expect(portrait.width / portrait.height, closeTo(9 / 16, 0.001));
      expect(pip(area, 9 / 16, portrait, portrait.size), portrait);
    });

    test('starts larger and scales on larger displays', () {
      expect(pip(desktop, 16 / 9).size, const Size(640, 360));
      const large = Rect.fromLTWH(-2560, 0, 2560, 1440);
      final bounds = pip(large, 16 / 9);
      expect(bounds.height, 480);
      expect(bounds.right, -24);
      expect(pip(large, 16 / 9, bounds), bounds);
    });

    test('picks the display with most overlap, ignoring zero/stale rects', () {
      const left = Rect.fromLTWH(-1280, 0, 1280, 776);
      const player = Rect.fromLTWH(-650, 20, 800, 550);
      expect(pipWorkArea(player, [Rect.zero, desktop, left]), left);
      expect(
        pipWorkArea(player.shift(const Offset(550, 0)), [Rect.zero, left, desktop]),
        desktop,
      );
      expect(pipWorkArea(player, const [Rect.zero]), isNull);
      expect(pipWorkArea(player, const []), isNull);
    });

    test('keeps a manually enlarged window over 700 logical pixels', () {
      const saved = Rect.fromLTWH(20, 30, 800, 450);
      expect(pip(desktop, 16 / 9, saved), saved);
    });

    test('only a manually resized window overrides a new default', () {
      final square = pip(desktop, 1);
      final rounded = Rect.fromLTWH(
        15,
        10,
        square.width + 0.5,
        square.height + 0.5,
      );
      expect(pip(desktop, 16 / 9, rounded, square.size), pip(desktop, 16 / 9));
      const custom = Rect.fromLTWH(20, 30, 480, 270);
      expect(pip(desktop, 16 / 9, custom, square.size), custom);
    });

    test('portrait to landscape does not inherit the narrow edge', () {
      final portrait = pip(desktop, 9 / 16);
      expect(portrait.height, 540);
      expect(pip(desktop, 16 / 9, portrait).size, const Size(640, 360));
    });

    test('small work areas and ultrawide videos keep their ratio', () {
      const area = Rect.fromLTWH(0, 0, 480, 320);
      final bounds = pip(area, 4);
      expect(bounds.size, const Size(480, 120));
      expect(bounds.left, 0);
      expect(bounds.bottom, lessThanOrEqualTo(area.bottom));
    });
  });

  group('calcPipBounds', () {
    const workArea = Rect.fromLTWH(0, 0, 1920, 1080);
    const targetSize = Size(497.7, 280.0);
    const minSize = Size(284.4, 160.0);
    const aspectRatio = 16 / 9;

    test('uses default target size placed at bottom-right when no saved bounds', () {
      final bounds = calcPipBounds(
        targetSize: targetSize,
        minSize: minSize,
        aspectRatio: aspectRatio,
        workArea: workArea,
      );
      expect(bounds.width, closeTo(497.7, 0.1));
      expect(bounds.height, closeTo(280.0, 0.1));
      expect(bounds.right, closeTo(1920 - 24.0, 0.1));
      expect(bounds.bottom, closeTo(1080 - 24.0, 0.1));
    });

    test('rejects corrupted/oversized saved bounds and falls back to targetSize', () {
      // 模拟误存主窗口尺寸（1093.5 x 720）时的场景
      const corruptedSaved = Rect.fromLTWH(100, 100, 1093.5, 720.0);
      final bounds = calcPipBounds(
        targetSize: targetSize,
        minSize: minSize,
        aspectRatio: aspectRatio,
        workArea: workArea,
        savedPipBounds: corruptedSaved,
      );
      expect(bounds.width, closeTo(497.7, 0.1));
      expect(bounds.height, closeTo(280.0, 0.1));
    });

    test('preserves valid saved size and adapts aspect ratio', () {
      const validSaved = Rect.fromLTWH(500, 300, 400.0, 225.0);
      final bounds = calcPipBounds(
        targetSize: targetSize,
        minSize: minSize,
        aspectRatio: aspectRatio,
        workArea: workArea,
        savedPipBounds: validSaved,
      );
      expect(bounds.width, closeTo(400.0, 0.1));
      expect(bounds.height, closeTo(400.0 / aspectRatio, 0.1));
      expect(bounds.left, 500.0);
      expect(bounds.top, 300.0);
    });

    test('clamps position inside work area when saved position is out of bounds', () {
      const outOfBoundsSaved = Rect.fromLTWH(1800, 1000, 400.0, 225.0);
      final bounds = calcPipBounds(
        targetSize: targetSize,
        minSize: minSize,
        aspectRatio: aspectRatio,
        workArea: workArea,
        savedPipBounds: outOfBoundsSaved,
      );
      expect(bounds.right, lessThanOrEqualTo(1920.0));
      expect(bounds.bottom, lessThanOrEqualTo(1080.0));
      expect(bounds.left, greaterThanOrEqualTo(0.0));
      expect(bounds.top, greaterThanOrEqualTo(0.0));
    });
  });
}
