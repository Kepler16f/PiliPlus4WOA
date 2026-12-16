#ifndef PILIPLUS_TOUCH_INPUT_GUARD_H_
#define PILIPLUS_TOUCH_INPUT_GUARD_H_

#include <windows.h>
#include <commctrl.h>

namespace piliplus {
constexpr UINT_PTR kTouchInputGuardId = 1;
// Matches UiaRootObjectId (-25) from <uiautomationcore.h> without pulling in
// UIAutomation headers/libs into minimal runner tests.
constexpr DWORD kUiaRootObjectId = static_cast<DWORD>(-25);
constexpr DWORD kObjIdClient = static_cast<DWORD>(OBJID_CLIENT);

inline bool IsWindowsAccessibilityAllowed() {
  wchar_t opt_in[8] = {};
  const DWORD len = ::GetEnvironmentVariableW(
      L"PILIPLUS_ENABLE_WINDOWS_A11Y", opt_in,
      static_cast<DWORD>(sizeof(opt_in) / sizeof(opt_in[0])));
  if (len == 1 && opt_in[0] == L'1') {
    return true;
  }
  BOOL screen_reader = FALSE;
  if (::SystemParametersInfoW(SPI_GETSCREENREADER, 0, &screen_reader, 0) &&
      screen_reader) {
    return true;
  }
  return false;
}

inline LRESULT CALLBACK TouchInputGuard(HWND window, UINT message, WPARAM wparam,
                                        LPARAM lparam, UINT_PTR subclass_id,
                                        DWORD_PTR) {
  // Flutter 3.47 can turn an uncaptured WM_MOUSEMOVE into a phantom mouse
  // down during touch input. Its matching touch-promoted mouse up is ignored.
  // Apply flutter/flutter#190029 at the engine's child HWND until the bundled
  // engine includes that fix. Hover and captured real mouse drags still pass.
  constexpr WPARAM kMouseButtons =
      MK_LBUTTON | MK_RBUTTON | MK_MBUTTON | MK_XBUTTON1 | MK_XBUTTON2;
  if (message == WM_MOUSEMOVE && (wparam & kMouseButtons) != 0 &&
      GetCapture() != window) {
    return 0;
  }
  // Flutter 3.47.9's Windows AccessibilityBridge has an unfixed use-after-free
  // (flutter/flutter#195448 / #175041 / #182444): any background UIA/MSAA
  // WM_GETOBJECT probe permanently enables semantics, and a rejected AXTree
  // reparenting update leaves dangling FlutterSemanticsFlags* pointers in
  // pending_semantics_node_updates_, crashing in SetRoleFromFlutterUpdate
  // (0xc0000005) on the next semantics commit. Suppress background probes when
  // no screen reader is active (opt-in via PILIPLUS_ENABLE_WINDOWS_A11Y=1).
  if (message == WM_GETOBJECT) {
    const DWORD obj_id = static_cast<DWORD>(static_cast<DWORD_PTR>(lparam));
    if ((obj_id == kUiaRootObjectId || obj_id == kObjIdClient) &&
        !IsWindowsAccessibilityAllowed()) {
      return ::DefWindowProcW(window, message, wparam, lparam);
    }
  }
  if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(window, TouchInputGuard, subclass_id);
  }
  return DefSubclassProc(window, message, wparam, lparam);
}
}  // namespace piliplus


#endif
