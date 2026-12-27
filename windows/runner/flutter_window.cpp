#include "flutter_window.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cwchar>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {
constexpr UINT kTrayIconCallbackMessage = WM_APP + 101;
constexpr UINT kTrayIconId = 1001;
constexpr UINT kMenuShowWindow = 2001;
constexpr UINT kMenuExitApp = 2002;
constexpr UINT kMenuToggleConnection = 2003;
constexpr UINT kMenuRoutingRule = 2011;
constexpr UINT kMenuRoutingGlobal = 2012;
constexpr UINT kMenuRoutingDirect = 2013;
constexpr UINT kMenuInboundSystemProxy = 2021;
constexpr UINT kMenuInboundTun = 2022;
constexpr wchar_t kSpeedOverlayClassName[] = L"CatchMeSpeedOverlayWindow";

struct ModeColorRgb {
  uint8_t r;
  uint8_t g;
  uint8_t b;
};

ModeColorRgb ResolveModeColor(bool connected, const std::string& routing_mode) {
  if (!connected) {
    return {100, 116, 139};  // #64748B 待命灰
  }
  if (routing_mode == "global") {
    return {59, 130, 246};  // #3B82F6 全局代理蓝
  }
  if (routing_mode == "direct") {
    return {245, 158, 11};  // #F59E0B 全局直连琥珀橙
  }
  return {16, 185, 129};  // #10B981 智能规则翠绿
}

std::wstring ResolveShortModeLabel(bool connected,
                                   const std::string& routing_mode) {
  if (!connected) return L"待命";
  if (routing_mode == "global") return L"全局";
  if (routing_mode == "direct") return L"直连";
  return L"规则";
}

std::wstring FormatCompactSpeed(double kb) {
  wchar_t buf[32]{};
  if (kb <= 0.5) {
    return L"0K";
  }
  if (kb >= 1024.0) {
    std::swprintf(buf, 32, L"%.1fM", kb / 1024.0);
    return buf;
  }
  std::swprintf(buf, 32, L"%dK", static_cast<int>(std::lround(kb)));
  return buf;
}

std::wstring FormatTooltipSpeed(double kb) {
  wchar_t buf[32]{};
  if (kb <= 0.5) {
    return L"0 KB/s";
  }
  if (kb >= 1024.0) {
    std::swprintf(buf, 32, L"%.1f MB/s", kb / 1024.0);
    return buf;
  }
  std::swprintf(buf, 32, L"%d KB/s", static_cast<int>(std::lround(kb)));
  return buf;
}

bool PointInTriangle(float px, float py, float ax, float ay, float bx, float by,
                     float cx, float cy) {
  const float d1 = (px - bx) * (ay - by) - (ax - bx) * (py - by);
  const float d2 = (px - cx) * (by - cy) - (bx - cx) * (py - cy);
  const float d3 = (px - ax) * (cy - ay) - (cx - ax) * (py - ay);
  const bool has_neg = (d1 < 0.0f) || (d2 < 0.0f) || (d3 < 0.0f);
  const bool has_pos = (d1 > 0.0f) || (d2 > 0.0f) || (d3 > 0.0f);
  return !(has_neg && has_pos);
}

bool IsModeGlyphPixel(float x, float y, bool connected,
                      const std::string& routing_mode) {
  if (!connected) {
    // 待命状态：居中的简洁白色双竖线暂停标记
    const bool left_bar = (x >= 11.2f && x <= 13.8f && y >= 9.5f && y <= 21.5f);
    const bool right_bar = (x >= 17.2f && x <= 19.8f && y >= 9.5f && y <= 21.5f);
    return left_bar || right_bar;
  }
  if (routing_mode == "global") {
    // 全局代理：白色经纬球环 + 十字轴线
    const float dx = x - 15.5f;
    const float dy = y - 15.5f;
    const float d = std::sqrt(dx * dx + dy * dy);
    const bool outer_ring = (d >= 5.2f && d <= 7.2f);
    const bool h_bar = (std::fabs(dy) <= 1.0f && d <= 6.8f);
    const bool v_bar = (std::fabs(dx) <= 1.0f && d <= 6.8f);
    return outer_ring || h_bar || v_bar;
  }
  if (routing_mode == "direct") {
    // 全局直连：向右直通箭头
    const bool shaft = (x >= 9.0f && x <= 18.0f && y >= 14.0f && y <= 17.0f);
    const bool head =
        PointInTriangle(x, y, 16.5f, 10.0f, 23.0f, 15.5f, 16.5f, 21.0f);
    return shaft || head;
  }
  // 智能规则分流：白色闪电标识
  const bool upper =
      PointInTriangle(x, y, 17.2f, 7.2f, 10.2f, 16.4f, 15.8f, 16.4f);
  const bool lower =
      PointInTriangle(x, y, 20.8f, 14.6f, 13.8f, 23.8f, 15.2f, 14.6f);
  return upper || lower;
}

HICON CreateModeBadgeIcon(bool connected, const std::string& routing_mode,
                          const std::string& inbound_mode) {
  constexpr int kSize = 32;
  BITMAPV5HEADER bi{};
  bi.bV5Size = sizeof(BITMAPV5HEADER);
  bi.bV5Width = kSize;
  bi.bV5Height = -kSize;  // top-down DIB
  bi.bV5Planes = 1;
  bi.bV5BitCount = 32;
  bi.bV5Compression = BI_BITFIELDS;
  bi.bV5RedMask = 0x00FF0000;
  bi.bV5GreenMask = 0x0000FF00;
  bi.bV5BlueMask = 0x000000FF;
  bi.bV5AlphaMask = 0xFF000000;

  void* raw_bits = nullptr;
  HDC screen_dc = GetDC(nullptr);
  HBITMAP color_bmp = CreateDIBSection(
      screen_dc, reinterpret_cast<BITMAPINFO*>(&bi), DIB_RGB_COLORS, &raw_bits,
      nullptr, 0);
  if (screen_dc) {
    ReleaseDC(nullptr, screen_dc);
  }
  if (!color_bmp || !raw_bits) {
    if (color_bmp) DeleteObject(color_bmp);
    return nullptr;
  }

  auto* pixels = static_cast<uint32_t*>(raw_bits);
  const ModeColorRgb bg = ResolveModeColor(connected, routing_mode);
  const bool is_tun = connected && inbound_mode == "tun";
  constexpr float kCenter = 15.5f;
  constexpr float kOuterRadius = 14.6f;

  for (int py = 0; py < kSize; ++py) {
    for (int px = 0; px < kSize; ++px) {
      const float fx = static_cast<float>(px);
      const float fy = static_cast<float>(py);
      const float dx = fx - kCenter;
      const float dy = fy - kCenter;
      const float dist = std::sqrt(dx * dx + dy * dy);

      float circle_alpha = std::clamp(kOuterRadius - dist + 0.5f, 0.0f, 1.0f);
      if (circle_alpha <= 0.0f) {
        pixels[py * kSize + px] = 0;
        continue;
      }

      float white_mix = 0.0f;
      if (is_tun && dist >= 11.4f && dist <= 13.6f) {
        // TUN 模式外圈白色识别环
        const float ring_in = std::clamp(dist - 11.4f + 0.4f, 0.0f, 1.0f);
        const float ring_out = std::clamp(13.6f - dist + 0.4f, 0.0f, 1.0f);
        white_mix = std::max(white_mix, std::min(ring_in, ring_out) * 0.92f);
      }

      if (IsModeGlyphPixel(fx, fy, connected, routing_mode)) {
        white_mix = 0.98f;
      }

      const float r_f =
          static_cast<float>(bg.r) * (1.0f - white_mix) + 255.0f * white_mix;
      const float g_f =
          static_cast<float>(bg.g) * (1.0f - white_mix) + 255.0f * white_mix;
      const float b_f =
          static_cast<float>(bg.b) * (1.0f - white_mix) + 255.0f * white_mix;

      const uint8_t a = static_cast<uint8_t>(std::lround(circle_alpha * 255.0f));
      const uint8_t r =
          static_cast<uint8_t>(std::lround(r_f * circle_alpha));
      const uint8_t g =
          static_cast<uint8_t>(std::lround(g_f * circle_alpha));
      const uint8_t b =
          static_cast<uint8_t>(std::lround(b_f * circle_alpha));

      pixels[py * kSize + px] = (static_cast<uint32_t>(a) << 24) |
                                (static_cast<uint32_t>(r) << 16) |
                                (static_cast<uint32_t>(g) << 8) |
                                static_cast<uint32_t>(b);
    }
  }

  HBITMAP mask_bmp = CreateBitmap(kSize, kSize, 1, 1, nullptr);
  ICONINFO ii{};
  ii.fIcon = TRUE;
  ii.hbmMask = mask_bmp;
  ii.hbmColor = color_bmp;
  HICON icon = CreateIconIndirect(&ii);

  if (mask_bmp) DeleteObject(mask_bmp);
  DeleteObject(color_bmp);
  return icon;
}

bool ExtractBoolArg(const flutter::EncodableMap& map, const char* key,
                    bool fallback) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it != map.end()) {
    if (const auto* v = std::get_if<bool>(&it->second)) {
      return *v;
    }
  }
  return fallback;
}

double ExtractDoubleArg(const flutter::EncodableMap& map, const char* key,
                        double fallback) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it != map.end()) {
    if (const auto* d = std::get_if<double>(&it->second)) {
      return *d;
    }
    if (const auto* i = std::get_if<int32_t>(&it->second)) {
      return static_cast<double>(*i);
    }
    if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
      return static_cast<double>(*i64);
    }
  }
  return fallback;
}

std::string ExtractStringArg(const flutter::EncodableMap& map, const char* key,
                             const std::string& fallback) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it != map.end()) {
    if (const auto* s = std::get_if<std::string>(&it->second)) {
      return *s;
    }
  }
  return fallback;
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // 注册窗口关闭拦截与系统托盘控制通道
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.catchme.proxy/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = this->GetHandle();
        if (call.method_name() == "hideToTray") {
          is_hidden_to_tray_ = true;
          if (hwnd) {
            ShowWindow(hwnd, SW_HIDE);
          }
          UpdateSpeedOverlayVisibility();
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "showWindow") {
          if (hwnd) {
            RestoreMainWindow(hwnd);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "updateTraySpeed") {
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            tray_connected_ = ExtractBoolArg(*args, "connected", false);
            tray_show_speed_ = ExtractBoolArg(*args, "showSpeed", true);
            tray_down_kb_ = ExtractDoubleArg(*args, "downKB", 0.0);
            tray_up_kb_ = ExtractDoubleArg(*args, "upKB", 0.0);
            tray_routing_mode_ =
                ExtractStringArg(*args, "routingMode", "rule");
            tray_inbound_mode_ =
                ExtractStringArg(*args, "inboundMode", "systemProxy");
            UpdateTrayVisuals();
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "exitApp") {
          allow_close_ = true;
          is_hidden_to_tray_ = false;
          DestroySpeedOverlayWindow();
          RemoveSystemTray();
          if (hwnd) {
            DestroyWindow(hwnd);
          }
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });

  InitSystemTray(GetHandle());
  UpdateTrayVisuals();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  DestroySpeedOverlayWindow();
  RemoveSystemTray();
  if (dynamic_mode_icon_) {
    DestroyIcon(dynamic_mode_icon_);
    dynamic_mode_icon_ = nullptr;
  }
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::InitSystemTray(HWND hwnd) {
  if (!hwnd || tray_added_) return;
  ZeroMemory(&tray_icon_, sizeof(tray_icon_));
  tray_icon_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_icon_.hWnd = hwnd;
  tray_icon_.uID = kTrayIconId;
  tray_icon_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_icon_.uCallbackMessage = kTrayIconCallbackMessage;
  tray_icon_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(tray_icon_.szTip, L"你追我呀 Proxy (后台运行中)");
  tray_added_ = Shell_NotifyIconW(NIM_ADD, &tray_icon_) == TRUE;
}

void FlutterWindow::RemoveSystemTray() {
  if (tray_added_) {
    Shell_NotifyIconW(NIM_DELETE, &tray_icon_);
    tray_added_ = false;
  }
}

void FlutterWindow::RestoreMainWindow(HWND hwnd) {
  is_hidden_to_tray_ = false;
  UpdateSpeedOverlayVisibility();
  ShowWindow(hwnd, SW_SHOW);
  ShowWindow(hwnd, SW_RESTORE);
  SetForegroundWindow(hwnd);
}

void FlutterWindow::UpdateTrayVisuals() {
  HWND hwnd = GetHandle();
  const std::string icon_key = (tray_connected_ ? "1:" : "0:") +
                               tray_routing_mode_ + ":" + tray_inbound_mode_;
  if (icon_key != last_icon_key_) {
    last_icon_key_ = icon_key;
    HICON new_icon = CreateModeBadgeIcon(tray_connected_, tray_routing_mode_,
                                         tray_inbound_mode_);
    if (new_icon) {
      HICON prev_icon = dynamic_mode_icon_;
      dynamic_mode_icon_ = new_icon;
      if (tray_added_) {
        tray_icon_.hIcon = dynamic_mode_icon_;
      }
      if (hwnd) {
        SendMessage(hwnd, WM_SETICON, ICON_SMALL,
                    reinterpret_cast<LPARAM>(dynamic_mode_icon_));
        SendMessage(hwnd, WM_SETICON, ICON_BIG,
                    reinterpret_cast<LPARAM>(dynamic_mode_icon_));
      }
      if (prev_icon) {
        DestroyIcon(prev_icon);
      }
    }
  }

  if (tray_added_) {
    std::wstring tip;
    if (!tray_connected_) {
      tip = L"你追我呀 Proxy · 待命未连接";
    } else {
      const std::wstring mode_label =
          tray_routing_mode_ == "global"
              ? L"全局代理"
              : (tray_routing_mode_ == "direct" ? L"全局直连" : L"智能规则");
      const std::wstring engine_label =
          tray_inbound_mode_ == "tun" ? L"TUN" : L"系统代理";
      tip = L"你追我呀 · " + mode_label + L" (" + engine_label + L")";
      if (tray_show_speed_) {
        tip += L"\n\u2193 " + FormatTooltipSpeed(tray_down_kb_) + L"  \u2191 " +
               FormatTooltipSpeed(tray_up_kb_);
      }
    }
    wcsncpy_s(tray_icon_.szTip, tip.c_str(), _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &tray_icon_);
  }

  UpdateSpeedOverlayVisibility();
  if (speed_overlay_hwnd_ && IsWindowVisible(speed_overlay_hwnd_)) {
    InvalidateRect(speed_overlay_hwnd_, nullptr, FALSE);
  }
}

void FlutterWindow::UpdateSpeedOverlayVisibility() {
  const bool should_show = is_hidden_to_tray_ && tray_show_speed_;
  if (should_show) {
    if (!speed_overlay_hwnd_) {
      CreateSpeedOverlayWindow();
    }
    if (speed_overlay_hwnd_) {
      ShowWindow(speed_overlay_hwnd_, SW_SHOWNOACTIVATE);
      SetWindowPos(speed_overlay_hwnd_, HWND_TOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
      InvalidateRect(speed_overlay_hwnd_, nullptr, FALSE);
    }
  } else if (speed_overlay_hwnd_) {
    ShowWindow(speed_overlay_hwnd_, SW_HIDE);
  }
}

void FlutterWindow::CreateSpeedOverlayWindow() {
  if (speed_overlay_hwnd_) return;

  HINSTANCE hinst = GetModuleHandle(nullptr);
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(WNDCLASSEXW);
  wc.style = CS_DBLCLKS;
  wc.lpfnWndProc = SpeedOverlayWndProc;
  wc.hInstance = hinst;
  wc.hCursor = LoadCursor(nullptr, IDC_SIZEALL);
  wc.lpszClassName = kSpeedOverlayClassName;
  RegisterClassExW(&wc);

  HDC screen_dc = GetDC(nullptr);
  const int dpi = screen_dc ? GetDeviceCaps(screen_dc, LOGPIXELSX) : 96;
  if (screen_dc) ReleaseDC(nullptr, screen_dc);

  const int width = MulDiv(192, dpi, 96);
  const int height = MulDiv(36, dpi, 96);
  const int margin = MulDiv(18, dpi, 96);

  RECT work_area{0, 0, 1920, 1040};
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work_area, 0);
  const int pos_x = work_area.right - width - margin;
  const int pos_y = work_area.bottom - height - margin;

  speed_overlay_hwnd_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_LAYERED | WS_EX_NOACTIVATE,
      kSpeedOverlayClassName, L"你追我呀网速悬浮条", WS_POPUP, pos_x, pos_y,
      width, height, nullptr, nullptr, hinst, this);

  if (speed_overlay_hwnd_) {
    SetLayeredWindowAttributes(speed_overlay_hwnd_, 0, 236, LWA_ALPHA);
    const int corner = MulDiv(18, dpi, 96);
    HRGN rgn = CreateRoundRectRgn(0, 0, width + 1, height + 1, corner, corner);
    if (rgn) {
      SetWindowRgn(speed_overlay_hwnd_, rgn, TRUE);
    }
  }
}

void FlutterWindow::DestroySpeedOverlayWindow() {
  if (speed_overlay_hwnd_) {
    DestroyWindow(speed_overlay_hwnd_);
    speed_overlay_hwnd_ = nullptr;
  }
}

void FlutterWindow::PaintSpeedOverlay(HWND overlay_hwnd) {
  PAINTSTRUCT ps{};
  HDC hdc = BeginPaint(overlay_hwnd, &ps);
  RECT rc{};
  GetClientRect(overlay_hwnd, &rc);
  const int w = rc.right - rc.left;
  const int h = rc.bottom - rc.top;
  if (w <= 0 || h <= 0) {
    EndPaint(overlay_hwnd, &ps);
    return;
  }

  HDC mem_dc = CreateCompatibleDC(hdc);
  HBITMAP mem_bmp = CreateCompatibleBitmap(hdc, w, h);
  HGDIOBJ old_bmp = SelectObject(mem_dc, mem_bmp);

  const int dpi = GetDeviceCaps(hdc, LOGPIXELSX);
  const int corner = MulDiv(18, dpi, 96);

  // 背景与圆角边框
  HBRUSH bg_brush = CreateSolidBrush(RGB(17, 22, 35));
  FillRect(mem_dc, &rc, bg_brush);
  DeleteObject(bg_brush);

  const ModeColorRgb mode_rgb =
      ResolveModeColor(tray_connected_, tray_routing_mode_);
  HPEN border_pen = CreatePen(
      PS_SOLID, 1,
      tray_connected_ ? RGB(mode_rgb.r / 2 + 28, mode_rgb.g / 2 + 28,
                            mode_rgb.b / 2 + 28)
                      : RGB(58, 68, 92));
  HBRUSH inner_brush = CreateSolidBrush(RGB(17, 22, 35));
  HGDIOBJ old_pen = SelectObject(mem_dc, border_pen);
  HGDIOBJ old_brush = SelectObject(mem_dc, inner_brush);
  RoundRect(mem_dc, 0, 0, w, h, corner, corner);
  SelectObject(mem_dc, old_pen);
  SelectObject(mem_dc, old_brush);
  DeleteObject(border_pen);
  DeleteObject(inner_brush);

  // 左侧模式彩色圆点（TUN 模式附带亮色外环）
  const int dot_size = MulDiv(10, dpi, 96);
  const int dot_x = MulDiv(12, dpi, 96);
  const int dot_y = (h - dot_size) / 2;
  if (tray_connected_ && tray_inbound_mode_ == "tun") {
    HPEN tun_pen = CreatePen(PS_SOLID, 2, RGB(226, 232, 240));
    HBRUSH mode_brush =
        CreateSolidBrush(RGB(mode_rgb.r, mode_rgb.g, mode_rgb.b));
    old_pen = SelectObject(mem_dc, tun_pen);
    old_brush = SelectObject(mem_dc, mode_brush);
    Ellipse(mem_dc, dot_x - 1, dot_y - 1, dot_x + dot_size + 1,
            dot_y + dot_size + 1);
    SelectObject(mem_dc, old_pen);
    SelectObject(mem_dc, old_brush);
    DeleteObject(tun_pen);
    DeleteObject(mode_brush);
  } else {
    HPEN mode_pen = CreatePen(PS_SOLID, 1, RGB(mode_rgb.r, mode_rgb.g, mode_rgb.b));
    HBRUSH mode_brush =
        CreateSolidBrush(RGB(mode_rgb.r, mode_rgb.g, mode_rgb.b));
    old_pen = SelectObject(mem_dc, mode_pen);
    old_brush = SelectObject(mem_dc, mode_brush);
    Ellipse(mem_dc, dot_x, dot_y, dot_x + dot_size, dot_y + dot_size);
    SelectObject(mem_dc, old_pen);
    SelectObject(mem_dc, old_brush);
    DeleteObject(mode_pen);
    DeleteObject(mode_brush);
  }

  SetBkMode(mem_dc, TRANSPARENT);
  HFONT mode_font = CreateFontW(
      -MulDiv(12, dpi, 96), 0, 0, 0, FW_BOLD, FALSE, FALSE, FALSE,
      DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Microsoft YaHei UI");
  HFONT speed_font = CreateFontW(
      -MulDiv(12, dpi, 96), 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
      DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, FIXED_PITCH | FF_MODERN, L"Consolas");

  // 模式标签
  HGDIOBJ old_font = SelectObject(mem_dc, mode_font);
  SetTextColor(mem_dc, RGB(mode_rgb.r, mode_rgb.g, mode_rgb.b));
  const std::wstring mode_text =
      ResolveShortModeLabel(tray_connected_, tray_routing_mode_);
  RECT mode_rc{dot_x + dot_size + MulDiv(6, dpi, 96), 0,
               MulDiv(66, dpi, 96), h};
  DrawTextW(mem_dc, mode_text.c_str(), -1, &mode_rc,
            DT_LEFT | DT_VCENTER | DT_SINGLELINE);

  // 实时上下行速率
  SelectObject(mem_dc, speed_font);
  const std::wstring down_text =
      L"\u2193" + FormatCompactSpeed(tray_connected_ ? tray_down_kb_ : 0.0);
  const std::wstring up_text =
      L"\u2191" + FormatCompactSpeed(tray_connected_ ? tray_up_kb_ : 0.0);

  const int split_x = MulDiv(128, dpi, 96);
  SetTextColor(mem_dc,
               tray_connected_ ? RGB(52, 211, 153) : RGB(148, 163, 184));
  RECT down_rc{MulDiv(68, dpi, 96), 0, split_x, h};
  DrawTextW(mem_dc, down_text.c_str(), -1, &down_rc,
            DT_LEFT | DT_VCENTER | DT_SINGLELINE);

  SetTextColor(mem_dc,
               tray_connected_ ? RGB(96, 165, 250) : RGB(148, 163, 184));
  RECT up_rc{split_x, 0, w - MulDiv(10, dpi, 96), h};
  DrawTextW(mem_dc, up_text.c_str(), -1, &up_rc,
            DT_LEFT | DT_VCENTER | DT_SINGLELINE);

  SelectObject(mem_dc, old_font);
  DeleteObject(mode_font);
  DeleteObject(speed_font);

  BitBlt(hdc, 0, 0, w, h, mem_dc, 0, 0, SRCCOPY);
  SelectObject(mem_dc, old_bmp);
  DeleteObject(mem_bmp);
  DeleteDC(mem_dc);
  EndPaint(overlay_hwnd, &ps);
}

LRESULT CALLBACK FlutterWindow::SpeedOverlayWndProc(HWND hwnd, UINT message,
                                                      WPARAM wparam,
                                                      LPARAM lparam) {
  if (message == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    auto* self = static_cast<FlutterWindow*>(cs->lpCreateParams);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
    return TRUE;
  }

  auto* self = reinterpret_cast<FlutterWindow*>(
      GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (!self) {
    return DefWindowProcW(hwnd, message, wparam, lparam);
  }

  switch (message) {
    case WM_PAINT:
      self->PaintSpeedOverlay(hwnd);
      return 0;
    case WM_ERASEBKGND:
      return 1;
    case WM_LBUTTONDOWN:
      ReleaseCapture();
      SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
      return 0;
    case WM_LBUTTONDBLCLK:
    case WM_NCLBUTTONDBLCLK:
      if (HWND main_hwnd = self->GetHandle()) {
        self->RestoreMainWindow(main_hwnd);
      }
      return 0;
    case WM_RBUTTONUP:
    case WM_NCRBUTTONUP:
      if (HWND main_hwnd = self->GetHandle()) {
        self->ShowTrayContextMenu(main_hwnd);
      }
      return 0;
    default:
      return DefWindowProcW(hwnd, message, wparam, lparam);
  }
}

void FlutterWindow::ShowTrayContextMenu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kMenuShowWindow, L"显示主窗口");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuToggleConnection,
              tray_connected_ ? L"断开代理连接" : L"开启代理连接");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(
      menu,
      MF_STRING | (tray_routing_mode_ == "rule" ? MF_CHECKED : MF_UNCHECKED),
      kMenuRoutingRule, L"智能规则分流");
  AppendMenuW(
      menu,
      MF_STRING | (tray_routing_mode_ == "global" ? MF_CHECKED : MF_UNCHECKED),
      kMenuRoutingGlobal, L"全局代理模式");
  AppendMenuW(
      menu,
      MF_STRING | (tray_routing_mode_ == "direct" ? MF_CHECKED : MF_UNCHECKED),
      kMenuRoutingDirect, L"全局直连模式");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu,
              MF_STRING | (tray_inbound_mode_ == "systemProxy" ? MF_CHECKED
                                                               : MF_UNCHECKED),
              kMenuInboundSystemProxy, L"系统代理模式");
  AppendMenuW(
      menu,
      MF_STRING | (tray_inbound_mode_ == "tun" ? MF_CHECKED : MF_UNCHECKED),
      kMenuInboundTun, L"TUN 虚拟网卡模式");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuExitApp, L"完全退出");

  POINT pt;
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd);
  UINT cmd = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_BOTTOMALIGN,
                            pt.x, pt.y, 0, hwnd, nullptr);
  DestroyMenu(menu);

  if (cmd == kMenuShowWindow) {
    RestoreMainWindow(hwnd);
  } else if (cmd == kMenuToggleConnection) {
    if (window_channel_) {
      window_channel_->InvokeMethod("onTrayToggleConnection", nullptr);
    }
  } else if (cmd == kMenuRoutingRule || cmd == kMenuRoutingGlobal ||
             cmd == kMenuRoutingDirect) {
    if (window_channel_) {
      const std::string mode =
          (cmd == kMenuRoutingGlobal)
              ? "global"
              : (cmd == kMenuRoutingDirect ? "direct" : "rule");
      window_channel_->InvokeMethod(
          "onTraySetRoutingMode",
          std::make_unique<flutter::EncodableValue>(mode));
    }
  } else if (cmd == kMenuInboundSystemProxy || cmd == kMenuInboundTun) {
    if (window_channel_) {
      const std::string inbound =
          (cmd == kMenuInboundTun) ? "tun" : "systemProxy";
      window_channel_->InvokeMethod(
          "onTraySetInboundMode",
          std::make_unique<flutter::EncodableValue>(inbound));
    }
  } else if (cmd == kMenuExitApp) {
    if (window_channel_) {
      window_channel_->InvokeMethod("onTrayExitRequested", nullptr);
    } else {
      allow_close_ = true;
      is_hidden_to_tray_ = false;
      DestroySpeedOverlayWindow();
      RemoveSystemTray();
      DestroyWindow(hwnd);
    }
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_GETMINMAXINFO: {
      auto* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
      HDC screen_dc = GetDC(hwnd);
      const int dpi = screen_dc ? GetDeviceCaps(screen_dc, LOGPIXELSX) : 96;
      if (screen_dc) ReleaseDC(hwnd, screen_dc);
      mmi->ptMinTrackSize.x = MulDiv(440, dpi, 96);
      mmi->ptMinTrackSize.y = MulDiv(560, dpi, 96);
      return 0;
    }
    case WM_CLOSE:
      if (!allow_close_ && window_channel_) {
        window_channel_->InvokeMethod("onCloseRequested", nullptr);
        return 0;
      }
      break;
    case kTrayIconCallbackMessage:
      if (lparam == WM_LBUTTONDBLCLK || lparam == WM_LBUTTONUP) {
        RestoreMainWindow(hwnd);
      } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayContextMenu(hwnd);
      }
      return 0;
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_POWERBROADCAST:
      if (wparam == PBT_APMRESUMEAUTOMATIC || wparam == PBT_APMRESUMESUSPEND) {
        if (window_channel_) {
          window_channel_->InvokeMethod(
              "onSystemWake",
              std::make_unique<flutter::EncodableValue>(
                  std::string("windows_power_resume")));
        }
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
