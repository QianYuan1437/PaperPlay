#include "flutter_window.h"

#include <optional>
#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "shell_identity.h"
#include "gpu_policy.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }
  paperplay::SetWindowIdentity(GetHandle());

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
  process_metrics_ = std::make_unique<ProcessMetrics>();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  metrics_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "paperplay/metrics",
      &flutter::StandardMethodCodec::GetInstance());
  metrics_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "setIconPalette") {
      const auto* index = call.arguments() ? std::get_if<int32_t>(call.arguments()) : nullptr;
      if (!index || *index < 0 || *index >= paperplay::kPaletteCount) {
        result->Error("invalid_argument", "Unknown icon palette");
        return;
      }
      paperplay::SetWindowIdentity(GetHandle(), *index);
      paperplay::SyncShortcutIcons(*index);
      result->Success();
      return;
    }
    if (call.method_name() == "gpuPolicy") {
      static const auto active = paperplay_gpu::Choice(paperplay_gpu::Read());
      const auto* requested = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
      if (requested && !paperplay_gpu::Write(*requested)) {
        result->Error("write_failed", "Could not save Windows GPU preference");
        return;
      }
      using V = flutter::EncodableValue;
      result->Success(V(flutter::EncodableMap{
        {V("requested"), V(paperplay_gpu::Choice(paperplay_gpu::Read()))},
        {V("active"), V(active)},
      }));
      return;
    }
    if (call.method_name() == "keepDisplayAwake") {
      const auto* enabled = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      if (!enabled) {
        result->Error("invalid_argument", "Expected a boolean");
        return;
      }
      SetThreadExecutionState(ES_CONTINUOUS | (*enabled ? (ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED) : 0));
      result->Success();
      return;
    }
    if (call.method_name() == "resetBackdrop") {
      // flutter_acrylic 1.1.4 does not clear the modern Windows 11 backdrop
      // when returning to solid/transparent. Reset it before applying the next
      // material so an old acrylic surface cannot remain underneath.
      const int none = 1;  // DWMSBT_NONE; SDK-independent for Windows 10 builds.
      DwmSetWindowAttribute(GetHandle(), 38, &none, sizeof(none));
      result->Success();
      return;
    }
    if (call.method_name() == "effects") {
      const auto supports_build = [](DWORD build) {
        OSVERSIONINFOEXW version{};
        version.dwOSVersionInfoSize = sizeof(version);
        version.dwMajorVersion = 10;
        version.dwBuildNumber = build;
        DWORDLONG mask = VerSetConditionMask(0, VER_MAJORVERSION, VER_GREATER_EQUAL);
        mask = VerSetConditionMask(mask, VER_BUILDNUMBER, VER_GREATER_EQUAL);
        return VerifyVersionInfoW(&version, VER_MAJORVERSION | VER_BUILDNUMBER, mask) != FALSE;
      };
      using V = flutter::EncodableValue;
      int backdrop = 0;
      const bool queried = SUCCEEDED(DwmGetWindowAttribute(GetHandle(), 38, &backdrop, sizeof(backdrop)));
      result->Success(V(flutter::EncodableMap{
        {V("acrylic"), V(supports_build(17134))},
        {V("mica"), V(supports_build(22000))},
        {V("backdropType"), queried ? V(backdrop) : V()},
      }));
      return;
    }
    if (call.method_name() != "sample") {
      result->NotImplemented();
      return;
    }
    const auto* reset = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
    process_metrics_->Sample(GetHandle(), reset && *reset, std::move(result));
  });

  audio_devices_ = new AudioDeviceMonitor(GetHandle());
  audio_devices_->Start();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (audio_devices_) { audio_devices_->Stop(); audio_devices_->Release(); audio_devices_ = nullptr; }
  process_metrics_.reset();
  metrics_channel_.reset();
  paperplay::ClearWindowIdentity(GetHandle());
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == AudioDeviceMonitor::kChanged) {
    if (metrics_channel_) metrics_channel_->InvokeMethod("audioDeviceChanged", nullptr);
    return 0;
  }
  if (message == ProcessMetrics::kReady) {
    if (process_metrics_) process_metrics_->Complete();
    return 0;
  }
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
