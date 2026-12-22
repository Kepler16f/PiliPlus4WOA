#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  static constexpr UINT_PTR kPlaybackKeepAliveTimerId = 0x504C;
  // Texture marks drive normal playback. Only nudge a sleeping compositor.
  static constexpr UINT kPlaybackKeepAliveIntervalMs = 250;
  bool playback_timer_resolution_ = false;

  void UpdatePlaybackKeepAliveTimer();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_sync_channel_;
  bool playback_keepalive_ = false;
  bool keepalive_timer_active_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
