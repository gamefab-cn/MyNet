#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr int kHotkeyIdRule = 1;
constexpr int kHotkeyIdGlobal = 2;
constexpr int kHotkeyIdDirect = 3;
constexpr int kHotkeyIdToggleConnection = 4;

bool TryGetInt(const flutter::EncodableValue& value, int* out) {
  if (const auto* v32 = std::get_if<int32_t>(&value)) {
    *out = static_cast<int>(*v32);
    return true;
  }
  if (const auto* v64 = std::get_if<int64_t>(&value)) {
    *out = static_cast<int>(*v64);
    return true;
  }
  return false;
}

int ActionToHotkeyId(const std::string& action) {
  if (action == "rule") return kHotkeyIdRule;
  if (action == "global") return kHotkeyIdGlobal;
  if (action == "direct") return kHotkeyIdDirect;
  if (action == "toggleConnection") return kHotkeyIdToggleConnection;
  return 0;
}

const char* HotkeyIdToAction(int id) {
  switch (id) {
    case kHotkeyIdRule:
      return "rule";
    case kHotkeyIdGlobal:
      return "global";
    case kHotkeyIdDirect:
      return "direct";
    case kHotkeyIdToggleConnection:
      return "toggleConnection";
    default:
      return nullptr;
  }
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_minimized)
    : project_(project), start_minimized_(start_minimized) {}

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
  SetupHotkeyChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  if (!start_minimized_) {
    flutter_controller_->engine()->SetNextFrameCallback([this]() {
      this->Show();
    });
  }

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending so the initial
  // surface is painted (and shown when not starting minimized).
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupHotkeyChannel() {
  hotkey_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yunsuo/hotkeys",
          &flutter::StandardMethodCodec::GetInstance());

  hotkey_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "setHotkeys") {
          result->NotImplemented();
          return;
        }
        UnregisterAllHotkeys();
        flutter::EncodableList failed;
        const HWND hwnd = GetHandle();
        if (call.arguments() != nullptr) {
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            for (const auto& entry : *args) {
              const auto* mode = std::get_if<std::string>(&entry.first);
              const auto* spec =
                  std::get_if<flutter::EncodableMap>(&entry.second);
              if (mode == nullptr || spec == nullptr) continue;
              const int id = ActionToHotkeyId(*mode);
              if (id == 0) continue;
              auto mod_it =
                  spec->find(flutter::EncodableValue("modifiers"));
              auto vk_it = spec->find(flutter::EncodableValue("vk"));
              if (mod_it == spec->end() || vk_it == spec->end()) continue;
              int modifiers = 0;
              int vk = 0;
              if (!TryGetInt(mod_it->second, &modifiers) ||
                  !TryGetInt(vk_it->second, &vk) ||
                  modifiers == 0 || vk <= 0 || hwnd == nullptr) {
                failed.push_back(flutter::EncodableValue(*mode));
                continue;
              }
              const UINT fs_modifiers =
                  static_cast<UINT>(modifiers) | MOD_NOREPEAT;
              if (!::RegisterHotKey(hwnd, id, fs_modifiers,
                                    static_cast<UINT>(vk))) {
                failed.push_back(flutter::EncodableValue(*mode));
              }
            }
          }
        }
        flutter::EncodableMap response;
        response[flutter::EncodableValue("failed")] =
            flutter::EncodableValue(failed);
        result->Success(flutter::EncodableValue(response));
      });
}

void FlutterWindow::UnregisterAllHotkeys() {
  const HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  ::UnregisterHotKey(hwnd, kHotkeyIdRule);
  ::UnregisterHotKey(hwnd, kHotkeyIdGlobal);
  ::UnregisterHotKey(hwnd, kHotkeyIdDirect);
  ::UnregisterHotKey(hwnd, kHotkeyIdToggleConnection);
}

void FlutterWindow::OnDestroy() {
  UnregisterAllHotkeys();
  hotkey_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_SHOWWINDOW:
      if (wparam == TRUE && flutter_controller_) {
        flutter_controller_->ForceRedraw();
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_HOTKEY: {
      const char* action = HotkeyIdToAction(static_cast<int>(wparam));
      if (action != nullptr && hotkey_channel_) {
        hotkey_channel_->InvokeMethod(
            "onHotkey",
            std::make_unique<flutter::EncodableValue>(std::string(action)));
        return 0;
      }
      break;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
