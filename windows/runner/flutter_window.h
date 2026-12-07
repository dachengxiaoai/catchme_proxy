#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <memory>
#include <string>

#include "win32_window.h"

class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void InitSystemTray(HWND hwnd);
  void RemoveSystemTray();
  void ShowTrayContextMenu(HWND hwnd);
  void RestoreMainWindow(HWND hwnd);
  void UpdateTrayVisuals();
  void UpdateSpeedOverlayVisibility();
  void CreateSpeedOverlayWindow();
  void DestroySpeedOverlayWindow();
  void PaintSpeedOverlay(HWND overlay_hwnd);
  static LRESULT CALLBACK SpeedOverlayWndProc(HWND hwnd, UINT message,
                                              WPARAM wparam, LPARAM lparam);

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;
  NOTIFYICONDATAW tray_icon_{};
  bool tray_added_ = false;
  bool allow_close_ = false;
  bool is_hidden_to_tray_ = false;

  bool tray_connected_ = false;
  bool tray_show_speed_ = true;
  double tray_down_kb_ = 0.0;
  double tray_up_kb_ = 0.0;
  std::string tray_routing_mode_ = "rule";
  std::string tray_inbound_mode_ = "systemProxy";
  std::string last_icon_key_;
  HICON dynamic_mode_icon_ = nullptr;
  HWND speed_overlay_hwnd_ = nullptr;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
