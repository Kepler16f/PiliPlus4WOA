import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/stat_detail.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/download/download/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/scroll_offset_helper.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollController;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:get/get.dart';

class LocalIntroController extends CommonIntroController {
  @override
  void queryVideoIntro() {}

  @override
  int get copyright => throw UnimplementedError();

  @override
  void actionLikeVideo() {}

  @override
  void actionShareVideo(context) {}

  @override
  void actionTriple() {}

  @override
  Future<void> actionFavVideo({bool isQuick = false}) async {}

  @override
  (Object, int) get getFavRidType => throw UnimplementedError();

  @override
  StatDetail? getStat() => null;

  @override
  bool get isShowOnlineTotal => false;

  @override
  void onChangeEpisode(BaseEpisodeItem episode) => throw UnimplementedError();

  late final Set<String> aidSet = {};

  @override
  bool get hasEpisodes => list.length > 1;

  @override
  void onClose() {
    aidSet.clear();
    videoPlayerServiceHandler?.onVideoDetailDispose(heroTag);
    super.onClose();
  }

  @override
  void onInit() {
    super.onInit();
    videoDetail.value.title = videoDetailCtr.args['title'];
    final controller = Get.find<DownloadController>();
    final list = <BiliDownloadEntryInfo>[];
    // 上游 2.2.0：下载列表改为「季 -> 页 -> 条目」三级结构。
    for (final season in controller.seasons) {
      for (final page in season.pages) {
        final items = page.entries..sort(downloadEntrySort);
        final completed = items.where((e) => e.isCompleted);
        list.addAllIf(completed.isNotEmpty, completed);
        if (completed.length == 1) {
          aidSet.add(page.pageId);
        }
      }
    }
    this.list.value = list;
    final currCid = videoDetailCtr.cid.value;
    final index = list.indexWhere((e) => e.cid == currCid);
    this.index.value = index;
    if (index != -1) {
      onVideoDetailChange(list[index]);
    }
    if (index != 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final (double offset, double remain) = calcFixedItemOffset(
          index: index,
          itemCount: list.length,
          // bottomPadding: ignore view padding
        );
        try {
          final state = videoDetailCtr.nestedKey.currentState;
          if (state != null && state.mounted) {
            final position =
                (state.innerController as ExtendedNestedScrollController)
                    .nestedPositions
                    .first;
            final adjustOffset = adjustScrollOffset(
              offset: offset,
              remain: remain,
              viewportDimension: position.viewportDimension,
            );
            position.localJumpTo(adjustOffset);
          } else if (videoDetailCtr.introScrollCtr?.hasClients ?? false) {
            final position = videoDetailCtr.introScrollCtr!.position;
            final adjustOffset = adjustScrollOffset(
              offset: offset,
              remain: remain,
              viewportDimension: position.viewportDimension,
            );
            position.jumpTo(adjustOffset);
          }
        } catch (_) {
          if (kDebugMode) rethrow;
        }
      });
    }
  }

  final index = (-1).obs;
  final list = RxList<BiliDownloadEntryInfo>();

  @override
  bool get canPrevPlay => list.length > 1 && index.value > 0;

  @override
  bool get canNextPlay {
    if (list.isEmpty || index.value < 0) return false;
    if (index.value + 1 < list.length) return true;
    return videoDetailCtr.plPlayerController.playRepeat == PlayRepeat.listCycle;
  }

  @override
  bool nextPlay({bool manual = true}) {
    final next = index.value + 1;
    if (next < list.length) {
      playIndex(next);
      return true;
    } else {
      final playCtr = videoDetailCtr.plPlayerController;
      if (playCtr.playRepeat == PlayRepeat.listCycle) {
        if (list.length == 1) {
          if (playCtr.videoPlayerController case final ctr?) {
            ctr.seek(Duration.zero).whenComplete(ctr.play);
          }
        } else {
          playIndex(0);
        }
        return true;
      }
    }
    return false;
  }

  @override
  bool prevPlay() {
    final prev = index.value - 1;
    if (prev >= 0) {
      playIndex(prev);
      return true;
    }
    return false;
  }

  void playIndex(
    int index, {
    BiliDownloadEntryInfo? entry,
  }) {
    entry ??= list[index];
    videoDetailCtr
      ..onReset()
      ..cover.value = entry.cover
      ..aid = entry.avid
      ..bvid = entry.bvid
      ..cid.value = entry.cid
      ..initFileSource(entry)
      ..playerInit();
    videoDetail
      ..value.title = entry.showTitle
      ..refresh();
    this.index.value = index;
    onVideoDetailChange(entry);
  }

  void onVideoDetailChange(BiliDownloadEntryInfo entry) {
    videoPlayerServiceHandler?.onVideoDetailChange(entry, entry.cid, heroTag);
  }

  void jumpToCurr([_]) {
    final (double offset, double remain) = calcFixedItemOffset(
      index: index.rawValue,
      itemCount: list.length,
    );
    try {
      final introScrollCtr = videoDetailCtr.introScrollCtr;
      if (introScrollCtr != null && introScrollCtr.hasClients) {
        final position = introScrollCtr.positions.last;
        final adjustOffset = adjustScrollOffset(
          offset: offset,
          remain: remain,
          viewportDimension: position.viewportDimension,
        );
        position.jumpTo(adjustOffset);
      } else {
        final state = videoDetailCtr.nestedKey.currentState;
        if (state != null && state.mounted) {
          final position =
              (state.innerController as ExtendedNestedScrollController)
                  .nestedPositions
                  .first;
          final adjustOffset = adjustScrollOffset(
            offset: offset,
            remain: remain,
            viewportDimension: position.viewportDimension,
          );
          position.localJumpTo(adjustOffset);
        }
      }
    } catch (_) {
      if (kDebugMode) rethrow;
    }
  }
}
