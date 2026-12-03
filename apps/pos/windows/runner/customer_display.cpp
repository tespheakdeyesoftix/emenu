#include "customer_display.h"

#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <algorithm>
#include <string>
#include <vector>
#include "flutter/generated_plugin_registrant.h"

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using List = flutter::EncodableList;
using Channel = flutter::MethodChannel<Value>;
constexpr char kChannel[] = "emenu/customer_display";

struct Screen {
  HMONITOR monitor;
  RECT bounds;
  std::string id;
};
BOOL CALLBACK CollectMonitor(HMONITOR monitor, HDC, LPRECT, LPARAM data) {
  MONITORINFOEXW info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) return TRUE;
  std::string id;
  for (const wchar_t* p = info.szDevice; *p; ++p) id.push_back(static_cast<char>(*p));
  reinterpret_cast<std::vector<Screen>*>(data)->push_back({monitor, info.rcMonitor, id});
  return TRUE;
}
std::vector<Screen> Screens(HWND cashier) {
  std::vector<Screen> screens;
  EnumDisplayMonitors(nullptr, nullptr, CollectMonitor, reinterpret_cast<LPARAM>(&screens));
  const auto main = MonitorFromWindow(cashier, MONITOR_DEFAULTTONEAREST);
  screens.erase(std::remove_if(screens.begin(), screens.end(),
      [main](const Screen& screen) { return screen.monitor == main; }), screens.end());
  std::sort(screens.begin(), screens.end(), [](const Screen& a, const Screen& b) { return a.id < b.id; });
  return screens;
}
}  // namespace

struct CustomerDisplayHost::State {
  HWND cashier;
  HMONITOR cashier_monitor;
  HWND window = nullptr;
  flutter::DartProject project;
  std::unique_ptr<Channel> channel;
  std::unique_ptr<Channel> receiver;
  std::unique_ptr<flutter::FlutterViewController> controller;
  Value latest = Value(Map{{Value("mode"), Value("idle")}});
  std::string screen_id;
  bool ready = false;

  State(flutter::FlutterEngine* engine, HWND owner, const flutter::DartProject& source)
      : cashier(owner), cashier_monitor(MonitorFromWindow(owner, MONITOR_DEFAULTTONEAREST)), project(source) {
    channel = std::make_unique<Channel>(engine->messenger(), kChannel,
                                        &flutter::StandardMethodCodec::GetInstance());
    channel->SetMethodCallHandler([this](const flutter::MethodCall<Value>& call,
                                       std::unique_ptr<flutter::MethodResult<Value>> result) {
      const auto& method = call.method_name();
      if (method == "screens") {
        List list;
        for (const auto& screen : Screens(cashier)) {
          list.emplace_back(Map{{Value("id"), Value(screen.id)}, {Value("name"), Value(screen.id)},
            {Value("width"), Value(static_cast<int>(screen.bounds.right - screen.bounds.left))},
            {Value("height"), Value(static_cast<int>(screen.bounds.bottom - screen.bounds.top))}});
        }
        result->Success(Value(list));
      } else if (method == "open") {
        const auto* args = call.arguments() ? std::get_if<Map>(call.arguments()) : nullptr;
        const std::string* id = nullptr;
        if (args) {
          const auto entry = args->find(Value("id"));
          if (entry != args->end()) id = std::get_if<std::string>(&entry->second);
        }
        if (!id || !Open(*id)) result->Error("customer_display", "Unable to open the selected external display");
        else result->Success();
      } else if (method == "close") {
        Close();
        result->Success();
      } else if (method == "status" || method == "stopMedia") {
        if (!receiver || !ready) { result->Success(Value()); return; }
        auto response = std::shared_ptr<flutter::MethodResult<Value>>(std::move(result));
        receiver->InvokeMethod(method, nullptr,
          std::make_unique<flutter::MethodResultFunctions<Value>>(
            [response](const Value* value) { if (value) response->Success(*value); else response->Success(); },
            [response](const std::string& code, const std::string& message, const Value* details) {
              if (details) response->Error(code, message, *details);
              else response->Error(code, message);
            },
            [response]() { response->NotImplemented(); }));
      } else if (method == "publish") {
        if (call.arguments()) latest = *call.arguments();
        if (receiver && ready) receiver->InvokeMethod("state", std::make_unique<Value>(latest));
        result->Success();
      } else result->NotImplemented();
    });
  }

  ~State() {
    channel->SetMethodCallHandler(nullptr);
    Close();
  }

  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT message, WPARAM wp, LPARAM lp) {
    if (message == WM_NCCREATE) {
      const auto create = reinterpret_cast<CREATESTRUCT*>(lp);
      SetWindowLongPtr(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    auto* self = reinterpret_cast<State*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
    if (!self) return DefWindowProc(hwnd, message, wp, lp);
    if (message == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
    if (message == WM_CLOSE) {
      ShowWindow(hwnd, SW_HIDE);
      self->channel->InvokeMethod("closed", nullptr);
      return 0;
    }
    if (self->controller) {
      const auto handled = self->controller->HandleTopLevelWindowProc(hwnd, message, wp, lp);
      if (handled) return *handled;
      if (message == WM_SIZE) {
        RECT area{};
        GetClientRect(hwnd, &area);
        MoveWindow(self->controller->view()->GetNativeWindow(), 0, 0,
                   area.right - area.left, area.bottom - area.top, TRUE);
        return 0;
      }
    }
    return DefWindowProc(hwnd, message, wp, lp);
  }

  bool Open(const std::string& id) {
    const auto screens = Screens(cashier);
    const auto selected = std::find_if(screens.begin(), screens.end(),
        [&id](const Screen& screen) { return screen.id == id; });
    if (selected == screens.end()) return false;
    if (window && screen_id == id) return true;
    Close();
    const auto rect = selected->bounds;
    const auto instance = GetModuleHandle(nullptr);
    constexpr wchar_t class_name[] = L"EmenuCustomerDisplay";
    WNDCLASSW window_class{};
    window_class.lpfnWndProc = WindowProc;
    window_class.hInstance = instance;
    window_class.lpszClassName = class_name;
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.hbrBackground = reinterpret_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
    RegisterClassW(&window_class);
    window = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, class_name,
        L"ePOS Customer Display", WS_POPUP, rect.left, rect.top,
        rect.right - rect.left, rect.bottom - rect.top, cashier, nullptr, instance, this);
    if (!window) return false;
    screen_id = id;
    auto display_project = project;
    display_project.set_dart_entrypoint("customerDisplayMain");
    display_project.set_dart_entrypoint_arguments({});
    controller = std::make_unique<flutter::FlutterViewController>(
        rect.right - rect.left, rect.bottom - rect.top, display_project);
    if (!controller->engine() || !controller->view()) { Close(); return false; }
    RegisterPlugins(controller->engine());
    receiver = std::make_unique<Channel>(controller->engine()->messenger(), kChannel,
                                          &flutter::StandardMethodCodec::GetInstance());
    receiver->SetMethodCallHandler([this](const flutter::MethodCall<Value>& call,
                                         std::unique_ptr<flutter::MethodResult<Value>> result) {
      if (call.method_name() == "ready") { ready = true; result->Success(latest); }
      else result->NotImplemented();
    });
    const auto child = controller->view()->GetNativeWindow();
    SetParent(child, window);
    MoveWindow(child, 0, 0, rect.right - rect.left, rect.bottom - rect.top, TRUE);
    ShowWindow(child, SW_SHOWNOACTIVATE);
    controller->engine()->SetNextFrameCallback([this]() {
      if (window) ShowWindow(window, SW_SHOWNOACTIVATE);
    });
    controller->ForceRedraw();
    return true;
  }

  void Close() {
    ready = false;
    if (receiver) receiver->SetMethodCallHandler(nullptr);
    receiver.reset();
    controller.reset();
    const auto previous = window;
    window = nullptr;
    screen_id.clear();
    if (previous) DestroyWindow(previous);
  }

  void Changed() {
    if (window) {
      const auto screens = Screens(cashier);
      const auto selected = std::find_if(screens.begin(), screens.end(),
        [this](const Screen& screen) { return screen.id == screen_id; });
      if (selected == screens.end()) ShowWindow(window, SW_HIDE);
      else {
        const auto rect = selected->bounds;
        SetWindowPos(window, nullptr, rect.left, rect.top, rect.right - rect.left,
                     rect.bottom - rect.top, SWP_NOACTIVATE | SWP_NOZORDER);
      }
    }
    channel->InvokeMethod("displaysChanged", nullptr);
  }
};

CustomerDisplayHost::CustomerDisplayHost(flutter::FlutterEngine* engine, HWND cashier,
                                         const flutter::DartProject& project)
    : state_(std::make_unique<State>(engine, cashier, project)) {}
CustomerDisplayHost::~CustomerDisplayHost() = default;
void CustomerDisplayHost::DisplaysChanged() { state_->Changed(); }
void CustomerDisplayHost::CashierMoved() {
  const auto current = MonitorFromWindow(state_->cashier, MONITOR_DEFAULTTONEAREST);
  if (current != state_->cashier_monitor) {
    state_->cashier_monitor = current;
    state_->Changed();
  }
}
