import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

void main() {
  test(
    'offline DASH audio plays from the primary file without a second track',
    () {
      final entry = BiliDownloadEntryInfo(
        mediaType: 2,
        hasDashAudio: true,
        audioOnly: true,
        typeTag: '80',
        isCompleted: true,
        totalBytes: 50,
        downloadedBytes: 50,
        title: 'Test',
        cover: '',
        preferedVideoQuality: 80,
        guessedTotalBytes: 50,
        totalTimeMilli: 1000,
        danmakuCount: 0,
        avid: 1,
        bvid: 'test',
      )..entryDirPath = 'cache';

      final audio = FileSource.fromEntry(entry);
      expect(audio.audioOnly, isTrue);
      expect(audio.audioSource, isNull);
      expect(
        audio.videoSource,
        path.join('cache', '80', PathUtils.videoNameType2),
      );
      entry.audioOnly = false;
      final dash = FileSource.fromEntry(entry);
      expect(dash.audioOnly, isFalse);
      expect(
        dash.audioSource,
        path.join('cache', '80', PathUtils.audioNameType2),
      );
      entry.mediaType = 1;
      final mp4 = FileSource.fromEntry(entry);
      expect(mp4.audioSource, isNull);
      expect(
        mp4.videoSource,
        path.join('cache', '80', PathUtils.videoNameType1),
      );
    },
  );
}
