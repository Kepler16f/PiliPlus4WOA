#include "flutter_window.h"

#include <optional>
#include <mmsystem.h>
#include "touch_input_guard.h"

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  const HWND view_window = flutter_controller_->view()->GetNativeWindow();
  if (!SetWindowSubclass(view_window, piliplus::TouchInputGuard, piliplus::kTouchInputGuardId, 0)) {
    OutputDebugString(L"PiliPlus: failed to install touch input guard\n");
    return false;
  }
  SetChildContent(view_window);

  // Set up window sync channel for atomic resize batches (e.g. PiP transition)
  window_sync_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "piliplus/window_sync",
          &flutter::StandardMethodCodec::GetInstance());
  window_sync_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "beginResizeBatch") {
          SetDeferChildResize(true);
          result->Success();
        } else if (call.method_name() == "endResizeBatch") {
          SetDeferChildResize(false);
          UpdatePlaybackKeepAliveTimer();
          if (flutter_controller_) {
            flutter_controller_->ForceRedraw();
          }
          result->Success();
        } else if (call.method_name() == "nudgeCompositor") {
          SetDeferChildResize(false);
          SyncChildContentSize();
          UpdatePlaybackKeepAliveTimer();
          if (flutter_controller_) {
            flutter_controller_->ForceRedraw();
          }
          result->Success();
        } else if (call.method_name() == "setPlaybackKeepAlive") {
          bool enabled = false;
          if (call.arguments() &&
              std::holds_alternative<bool>(*call.arguments())) {
            enabled = std::get<bool>(*call.arguments());
          }
          playback_keepalive_ = enabled;
          UpdatePlaybackKeepAliveTimer();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  // flutter_controller_->engine()->SetNextFrameCallback([&]() {
  //   this->Show();
  // });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::UpdatePlaybackKeepAliveTimer() {
  const HWND hwnd = GetHandle();
  // Keep media timers accurate even when minimized, independently of redraws.
  if (playback_keepalive_ && !playback_timer_resolution_) {
    playback_timer_resolution_ = ::timeBeginPeriod(1) == TIMERR_NOERROR;
  } else if (!playback_keepalive_ && playback_timer_resolution_) {
    ::timeEndPeriod(1);
    playback_timer_resolution_ = false;
  }
  const bool should_run = playback_keepalive_ && flutter_controller_ &&
                          hwnd && ::IsWindowVisible(hwnd) &&
                          !::IsIconic(hwnd);
  if (should_run && !keepalive_timer_active_) {
    if (!IsDeferringChildResize()) flutter_controller_->ForceRedraw();
    if (::SetTimer(hwnd, kPlaybackKeepAliveTimerId,
                   kPlaybackKeepAliveIntervalMs, nullptr) != 0) {
      keepalive_timer_active_ = true;
    }
  } else if (!should_run && keepalive_timer_active_) {
    if (hwnd) {
      ::KillTimer(hwnd, kPlaybackKeepAliveTimerId);
    }
    keepalive_timer_active_ = false;
  }
}

void FlutterWindow::OnDestroy() {
  playback_keepalive_ = false;
  UpdatePlaybackKeepAliveTimer();
  if (window_sync_channel_) {
    window_sync_channel_->SetMethodCallHandler(nullptr);
    window_sync_channel_ = nullptr;
  }

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // WM_SIZE also fires for minimize, restore, DPI and frame style changes.
  // Only the interactive move/resize loop represents a user's PiP preference.
  if (window_sync_channel_ &&
      (message == WM_ENTERSIZEMOVE || message == WM_EXITSIZEMOVE)) {
    window_sync_channel_->InvokeMethod(
        message == WM_ENTERSIZEMOVE ? "beginUserMoveResize" : "endUserMoveResize",
        nullptr);
  }
  const bool affects_visibility =
      message == WM_SIZE || message == WM_SHOWWINDOW ||
      message == WM_WINDOWPOSCHANGED || message == WM_DISPLAYCHANGE ||
      message == WM_POWERBROADCAST;
  const bool display_or_power_resume =
      message == WM_DISPLAYCHANGE ||
      (message == WM_POWERBROADCAST &&
       (wparam == PBT_APMRESUMEAUTOMATIC || wparam == PBT_APMRESUMESUSPEND));

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      if (affects_visibility) {
        if (display_or_power_resume) {
          SyncChildContentSize();
        }
        UpdatePlaybackKeepAliveTimer();
        if (display_or_power_resume && flutter_controller_ &&
            ::IsWindowVisible(hwnd) && !::IsIconic(hwnd) &&
            !IsDeferringChildResize()) {
          flutter_controller_->ForceRedraw();
        }
      }
      return *result;
    }
  }

  switch (message) {
    case WM_TIMER:
      if (wparam == kPlaybackKeepAliveTimerId) {
        if (!playback_keepalive_ || !flutter_controller_ ||
            !::IsWindowVisible(hwnd) || ::IsIconic(hwnd)) {
          UpdatePlaybackKeepAliveTimer();
          return 0;
        }
        // Unfocused PiP / desktop playback under Flutter Windows can stall
        // scheduling external texture callbacks until a Win32 event wakes it.
        if (!IsDeferringChildResize()) {
          flutter_controller_->ForceRedraw();
        }
        return 0;
      }
      break;

    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  const LRESULT result =
      Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  if (affects_visibility) {
    if (display_or_power_resume) {
      SyncChildContentSize();
    }
    UpdatePlaybackKeepAliveTimer();
    if (display_or_power_resume && flutter_controller_ &&
        ::IsWindowVisible(hwnd) && !::IsIconic(hwnd) &&
        !IsDeferringChildResize()) {
      flutter_controller_->ForceRedraw();
    }
  }
  return result;
}
