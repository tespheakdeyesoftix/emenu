#include "receipt_printer.h"
#include <windows.h>
#include <winspool.h>
#include <setupapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <algorithm>
#include <memory>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using List = flutter::EncodableList;
const Value& Get(const Map& map, const char* name) { return map.at(Value(name)); }
int Number(const Map& map, const char* name) {
  const auto& value = Get(map, name);
  if (const auto* integer = std::get_if<int32_t>(&value)) return *integer;
  return static_cast<int>(std::get<int64_t>(value));
}
std::wstring Wide(const std::string& text) {
  int size = MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  std::wstring value(size, 0);
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), value.data(), size);
  return value;
}
std::string Utf8(const wchar_t* text) {
  int size = WideCharToMultiByte(CP_UTF8, 0, text, -1, nullptr, 0, nullptr, nullptr);
  if (size < 1) return "";
  std::string result(size, 0);
  WideCharToMultiByte(CP_UTF8, 0, text, -1, result.data(), size, nullptr, nullptr);
  result.pop_back();
  return result;
}
struct Printer {
  HANDLE handle = nullptr;
  HDC dc = nullptr;
  std::vector<BYTE> mode;
  std::wstring name;
  Printer(const Map& args, int length_mm = 300) {
    name = Wide(std::get<std::string>(Get(args, "name")));
    if (!OpenPrinterW(name.data(), &handle, nullptr)) throw std::runtime_error("Cannot open selected printer");
    LONG size = DocumentPropertiesW(nullptr, handle, name.data(), nullptr, nullptr, 0);
    if (size <= 0) { ClosePrinter(handle); handle = nullptr; throw std::runtime_error("Printer settings unavailable"); }
    mode.resize(size);
    auto* settings = reinterpret_cast<DEVMODEW*>(mode.data());
    if (DocumentPropertiesW(nullptr, handle, name.data(), settings, nullptr, DM_OUT_BUFFER) != IDOK) {
      ClosePrinter(handle); handle = nullptr; throw std::runtime_error("Cannot read printer settings");
    }
    settings->dmFields |= DM_PAPERSIZE | DM_PAPERWIDTH | DM_PAPERLENGTH | DM_ORIENTATION | DM_COPIES | DM_SCALE;
    settings->dmPaperSize = DMPAPER_USER;
    settings->dmPaperWidth = static_cast<short>(Number(args, "paperMm") * 10);
    settings->dmPaperLength = static_cast<short>(std::clamp(length_mm, 30, 300) * 10);
    settings->dmOrientation = DMORIENT_PORTRAIT;
    settings->dmCopies = 1;
    settings->dmScale = 100;
    dc = CreateDCW(L"WINSPOOL", name.c_str(), nullptr, settings);
    if (!dc) { ClosePrinter(handle); handle = nullptr; throw std::runtime_error("Cannot create printer graphics context"); }
  }
  ~Printer() { if (dc) DeleteDC(dc); if (handle) ClosePrinter(handle); }
};
List Printers() {
  DWORD size = 0, count = 0;
  EnumPrintersW(PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS, nullptr, 4, nullptr, 0, &size, &count);
  if (size == 0) return {};
  std::vector<BYTE> bytes(size);
  if (!EnumPrintersW(PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS, nullptr, 4, bytes.data(), size, &size, &count)) throw std::runtime_error("Cannot list printers");
  auto* rows = reinterpret_cast<PRINTER_INFO_4W*>(bytes.data());
  List result;
  for (DWORD i = 0; i < count; ++i) result.emplace_back(Utf8(rows[i].pPrinterName));
  return result;
}
Value Run(const std::string& method, const Map& args) {
  if (method == "printers") return Value(Printers());
  if (method == "devices") {
    List result;
    for (const auto& name : Printers()) {
      result.emplace_back(Map{{Value("name"), name},
        {Value("transport"), Value("windows")},
        {Value("description"), Value("Windows printer (USB / Bluetooth / network)")}});
    }
    // Paired Bluetooth SPP and USB serial printers expose a Windows COM port.
    const GUID ports = {0x4d36e978, 0xe325, 0x11ce, {0xbf,0xc1,0x08,0x00,0x2b,0xe1,0x03,0x18}};
    HDEVINFO devices = SetupDiGetClassDevsW(&ports, nullptr, nullptr, DIGCF_PRESENT);
    if (devices != INVALID_HANDLE_VALUE) {
      SP_DEVINFO_DATA device{}; device.cbSize = sizeof(device);
      for (DWORD i = 0; SetupDiEnumDeviceInfo(devices, i, &device); ++i) {
        HKEY key = SetupDiOpenDevRegKey(devices, &device, DICS_FLAG_GLOBAL, 0, DIREG_DEV, KEY_READ);
        if (key == INVALID_HANDLE_VALUE) continue;
        wchar_t port[128]{}; DWORD bytes = sizeof(port);
        auto status = RegGetValueW(key, nullptr, L"PortName", RRF_RT_REG_SZ, nullptr, port, &bytes);
        RegCloseKey(key);
        if (status != ERROR_SUCCESS || wcsncmp(port, L"COM", 3) != 0) continue;
        wchar_t friendly[512]{};
        SetupDiGetDeviceRegistryPropertyW(devices, &device, SPDRP_FRIENDLYNAME, nullptr,
          reinterpret_cast<BYTE*>(friendly), sizeof(friendly), nullptr);
        result.emplace_back(Map{{Value("name"), Value(Utf8(port))},
          {Value("transport"), Value("serial")},
          {Value("description"), Value(Utf8(friendly))}});
      }
      SetupDiDestroyDeviceInfoList(devices);
    }
    return Value(result);
  }
  if (method == "serial") {
    auto name = std::get<std::string>(Get(args, "name"));
    if (name.size() < 4 || name.size() > 8 || name.substr(0, 3) != "COM" ||
        name.find_first_not_of("0123456789", 3) != std::string::npos) {
      throw std::runtime_error("Invalid serial printer port");
    }
    auto path = Wide("\\\\.\\" + name);
    HANDLE serial = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, 0, nullptr);
    if (serial == INVALID_HANDLE_VALUE) throw std::runtime_error("Cannot open serial printer");
    DCB state{}; state.DCBlength = sizeof(state);
    bool success = GetCommState(serial, &state) != 0;
    state.BaudRate = Number(args, "baudRate"); state.ByteSize = 8;
    state.Parity = NOPARITY; state.StopBits = ONESTOPBIT;
    state.fBinary = TRUE; state.fParity = FALSE;
    state.fOutxCtsFlow = FALSE; state.fOutxDsrFlow = FALSE;
    state.fDtrControl = DTR_CONTROL_ENABLE; state.fRtsControl = RTS_CONTROL_ENABLE;
    state.fOutX = FALSE; state.fInX = FALSE; state.fAbortOnError = FALSE;
    COMMTIMEOUTS timeouts{}; timeouts.WriteTotalTimeoutConstant = 5000;
    success = success && SetCommState(serial, &state) && SetCommTimeouts(serial, &timeouts);
    const auto& bytes = std::get<std::vector<uint8_t>>(Get(args, "bytes"));
    size_t offset = 0;
    while (success && offset < bytes.size()) {
      DWORD written = 0;
      DWORD count = static_cast<DWORD>(std::min<size_t>(4096, bytes.size() - offset));
      success = WriteFile(serial, bytes.data() + offset, count, &written, nullptr) && written > 0;
      offset += written;
    }
    CloseHandle(serial);
    if (!success) throw std::runtime_error("Serial print failed; check printer before retrying");
    return Value(1);
  }
  if (method == "geometry") {
    Printer printer(args);
    if (GetDeviceCaps(printer.dc, LOGPIXELSX) != GetDeviceCaps(printer.dc, LOGPIXELSY)) throw std::runtime_error("Printer must use square raster pixels");
    return Value(Map{
      {Value("dpi"), Value(GetDeviceCaps(printer.dc, LOGPIXELSX))},
      {Value("widthDots"), Value(std::min(GetDeviceCaps(printer.dc, HORZRES),
          static_cast<int>(Number(args, "paperMm") * GetDeviceCaps(printer.dc, LOGPIXELSX) / 25.4) -
          (GetDeviceCaps(printer.dc, PHYSICALWIDTH) - GetDeviceCaps(printer.dc, HORZRES))))},
      {Value("hardwareLeftDots"), Value(GetDeviceCaps(printer.dc, PHYSICALOFFSETX))},
    });
  }
  if (method == "raw") {
    auto name = Wide(std::get<std::string>(Get(args, "name")));
    HANDLE handle = nullptr;
    if (!OpenPrinterW(name.data(), &handle, nullptr)) throw std::runtime_error("Cannot open selected printer");
    auto title = Wide(std::get<std::string>(Get(args, "title")));
    wchar_t raw[] = L"RAW";
    DOC_INFO_1W doc{title.data(), nullptr, raw};
    DWORD job = StartDocPrinterW(handle, 1, reinterpret_cast<BYTE*>(&doc));
    if (!job) { ClosePrinter(handle); throw std::runtime_error("Cannot start raw print job"); }
    const auto& bytes = std::get<std::vector<uint8_t>>(Get(args, "bytes"));
    size_t offset = 0;
    bool success = StartPagePrinter(handle) != 0;
    while (success && offset < bytes.size()) {
      DWORD written = 0;
      const DWORD chunk = static_cast<DWORD>(std::min<size_t>(65536, bytes.size() - offset));
      success = WritePrinter(handle, const_cast<uint8_t*>(bytes.data() + offset), chunk, &written) && written > 0;
      offset += written;
    }
    if (success) success = EndPagePrinter(handle) && EndDocPrinter(handle);
    if (!success) AbortPrinter(handle);
    ClosePrinter(handle);
    if (!success) throw std::runtime_error("Raw job was not accepted completely; check printer before retrying");
    return Value(static_cast<int64_t>(job));
  }
  if (method != "raster") throw std::runtime_error("Unsupported print operation");
  const int dpi = Number(args, "dpi"), width = Number(args, "width"), height = Number(args, "height"), copies = Number(args, "copies");
  if (dpi < 72 || width < 1 || height < 1 || copies < 1 || copies > 10) throw std::runtime_error("Invalid raster job");
  Printer printer(args, static_cast<int>(height * 25.4 / dpi + 6));
  if (GetDeviceCaps(printer.dc, LOGPIXELSX) != dpi || GetDeviceCaps(printer.dc, LOGPIXELSY) != dpi || GetDeviceCaps(printer.dc, HORZRES) < width) throw std::runtime_error("Printer geometry changed; reconfigure printer");
  auto title = Wide(std::get<std::string>(Get(args, "title")));
  std::wstring output;
  if (args.count(Value("outputPath"))) output = Wide(std::get<std::string>(Get(args, "outputPath")));
  DOCINFOW doc{};
  doc.cbSize = sizeof(doc); doc.lpszDocName = title.c_str(); doc.lpszOutput = output.empty() ? nullptr : output.c_str();
  int job = StartDocW(printer.dc, &doc);
  if (job <= 0) throw std::runtime_error("Cannot start graphics print job");
  bool success = true;
  const int pageHeight = GetDeviceCaps(printer.dc, VERTRES);
  const auto& bands = std::get<List>(Get(args, "bands"));
  for (int copy = 0; copy < copies && success; ++copy) {
    int y = 0, expectedTop = 0;
    success = StartPage(printer.dc) > 0;
    for (const auto& entry : bands) {
      if (!success) break;
      const auto& band = std::get<Map>(entry);
      int rows = Number(band, "height");
      const auto& rgba = std::get<std::vector<uint8_t>>(Get(band, "rgba"));
      if (Number(band, "top") != expectedTop || rows <= 0 || rgba.size() != static_cast<size_t>(width) * rows * 4) { success = false; break; }
      expectedTop += rows;
      auto bgra = rgba;
      for (size_t i = 0; i < bgra.size(); i += 4) std::swap(bgra[i], bgra[i+2]);
      BITMAPINFO info{};
      info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER); info.bmiHeader.biWidth = width;
      info.bmiHeader.biHeight = -rows; info.bmiHeader.biPlanes = 1; info.bmiHeader.biBitCount = 32; info.bmiHeader.biCompression = BI_RGB;
      for (int sourceY = 0; sourceY < rows && success;) {
        if (y == pageHeight) { success = EndPage(printer.dc) > 0 && StartPage(printer.dc) > 0; y = 0; }
        int count = std::min(pageHeight - y, rows - sourceY);
        // Source and destination dimensions are identical: no bitmap rescaling.
        int drawn = StretchDIBits(printer.dc, 0, y, width, count, 0, sourceY, width, count, bgra.data(), &info, DIB_RGB_COLORS, SRCCOPY);
        if (drawn == static_cast<int>(GDI_ERROR) || drawn == 0) success = false;
        y += count; sourceY += count;
      }
    }
    if (expectedTop != height) success = false;
    if (success) success = EndPage(printer.dc) > 0;
  }
  if (success) success = EndDoc(printer.dc) > 0;
  if (!success) { AbortDoc(printer.dc); throw std::runtime_error("Graphics job failed; check printer before retrying"); }
  return Value(job);
}
}  // namespace

void RegisterReceiptPrinter(flutter::BinaryMessenger* messenger) {
  flutter::MethodChannel<Value> channel(messenger, "emenu/receipt_printer", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([](const flutter::MethodCall<Value>& call, std::unique_ptr<flutter::MethodResult<Value>> result) {
    auto method = call.method_name();
    auto args = call.arguments() && std::holds_alternative<Map>(*call.arguments()) ? std::get<Map>(*call.arguments()) : Map{};
    // Spooling can wait for a network printer; never block Flutter's UI thread.
    std::thread([method, args = std::move(args), result = std::move(result)]() mutable {
      try { result->Success(Run(method, args)); }
      catch (const std::exception& error) { result->Error("PRINT_FAILED", error.what()); }
    }).detach();
  });
}
