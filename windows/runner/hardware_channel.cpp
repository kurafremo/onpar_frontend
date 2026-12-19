#include "hardware_channel.h"

#include <winspool.h>
#include <commdlg.h>

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <string>
#include <vector>

namespace {

std::string WideToUtf8(const wchar_t* wstr) {
  if (!wstr || wstr[0] == L'\0') {
    return std::string();
  }
  int len = WideCharToMultiByte(CP_UTF8, 0, wstr, -1, nullptr, 0, nullptr,
                                nullptr);
  if (len <= 1) {
    return std::string();
  }
  std::string out(static_cast<size_t>(len - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wstr, -1, out.data(), len, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& str) {
  if (str.empty()) {
    return std::wstring();
  }
  int len = MultiByteToWideChar(CP_UTF8, 0, str.c_str(),
                                static_cast<int>(str.size()), nullptr, 0);
  if (len <= 0) {
    return std::wstring();
  }
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, str.c_str(), static_cast<int>(str.size()),
                      out.data(), len);
  return out;
}

std::string FormatWin32Error(DWORD err) {
  if (err == 0) {
    return "";
  }
  LPWSTR buf = nullptr;
  DWORD size = FormatMessageW(
      FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
          FORMAT_MESSAGE_IGNORE_INSERTS,
      nullptr, err, MAKELANGID(LANG_NEUTRAL, SUBLANG_DEFAULT),
      reinterpret_cast<LPWSTR>(&buf), 0, nullptr);
  std::string msg;
  if (size > 0 && buf != nullptr) {
    msg = WideToUtf8(buf);
    while (!msg.empty() &&
           (msg.back() == '\r' || msg.back() == '\n' || msg.back() == ' ')) {
      msg.pop_back();
    }
  }
  if (buf != nullptr) {
    LocalFree(buf);
  }
  return msg;
}

std::string GetDefaultPrinterNameUtf8() {
  DWORD needed = 0;
  GetDefaultPrinterW(nullptr, &needed);
  if (needed == 0) {
    return "";
  }
  std::vector<wchar_t> buf(needed, L'\0');
  if (GetDefaultPrinterW(buf.data(), &needed)) {
    return WideToUtf8(buf.data());
  }
  return "";
}

// Dart tarafındaki PrinterService.thermalPrinterKeywords ile aynı öncelik sırası.
const char* const kThermalKeywords[] = {
    "palmx", "dxp-400", "dxp400", "dxp",  "4barcode", "4b-",   "2074",
    "xprinter", "xp-",   "argox",  "zebra", "zd220",  "zd420", "tsc",
    "godex", "gprinter", "bixolon", "hprt", "tspl",   "zpl",   "barcode",
    "label", "etiket"};

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}

// Boş yazıcı adı geldiğinde: termal anahtar kelime (önce çevrimiçi) -> Windows varsayılan yazıcı.
// OpenPrinterW asla boş adla çağrılmaz. resolved_by: "thermal_keyword" | "default_printer" | "".
std::string ResolveThermalPrinterNameUtf8(std::string* resolved_by) {
  DWORD flags = PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS;
  DWORD needed = 0;
  DWORD returned = 0;
  EnumPrintersW(flags, nullptr, 2, nullptr, 0, &needed, &returned);
  if (needed > 0) {
    std::vector<BYTE> buffer(needed);
    if (EnumPrintersW(flags, nullptr, 2, buffer.data(), needed, &needed,
                      &returned)) {
      auto* infos = reinterpret_cast<PRINTER_INFO_2W*>(buffer.data());
      for (int pass = 0; pass < 2; ++pass) {
        const bool online_only = (pass == 0);
        for (const char* kw : kThermalKeywords) {
          for (DWORD i = 0; i < returned; ++i) {
            const PRINTER_INFO_2W& info = infos[i];
            const bool offline =
                (info.Attributes & PRINTER_ATTRIBUTE_WORK_OFFLINE) != 0 ||
                (info.Status & PRINTER_STATUS_OFFLINE) != 0;
            if (online_only && offline) continue;
            std::string name = WideToUtf8(info.pPrinterName);
            if (name.empty()) continue;
            if (ToLowerAscii(name).find(kw) != std::string::npos) {
              *resolved_by = "thermal_keyword";
              return name;
            }
          }
        }
      }
    }
  }
  std::string def = GetDefaultPrinterNameUtf8();
  if (!def.empty()) {
    *resolved_by = "default_printer";
    return def;
  }
  resolved_by->clear();
  return "";
}

flutter::EncodableList HandleListPrinters() {
  flutter::EncodableList result_list;
  const std::string default_printer = GetDefaultPrinterNameUtf8();

  DWORD flags = PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS;
  DWORD needed = 0;
  DWORD returned = 0;
  EnumPrintersW(flags, nullptr, 2, nullptr, 0, &needed, &returned);
  if (needed == 0) {
    return result_list;
  }

  std::vector<BYTE> buffer(needed);
  if (!EnumPrintersW(flags, nullptr, 2, buffer.data(), needed, &needed,
                     &returned)) {
    return result_list;
  }

  auto* infos = reinterpret_cast<PRINTER_INFO_2W*>(buffer.data());
  for (DWORD i = 0; i < returned; ++i) {
    const PRINTER_INFO_2W& info = infos[i];
    std::string name = WideToUtf8(info.pPrinterName);
    if (name.empty()) continue;

    std::string share_name = WideToUtf8(info.pShareName);
    std::string port_name = WideToUtf8(info.pPortName);
    std::string driver_name = WideToUtf8(info.pDriverName);
    bool is_shared = (info.Attributes & PRINTER_ATTRIBUTE_SHARED) != 0;
    bool is_offline =
        (info.Attributes & PRINTER_ATTRIBUTE_WORK_OFFLINE) != 0 ||
        (info.Status & PRINTER_STATUS_OFFLINE) != 0;
    bool is_default = (!default_printer.empty() && name == default_printer);

    flutter::EncodableMap entry;
    entry[flutter::EncodableValue("name")] = flutter::EncodableValue(name);
    entry[flutter::EncodableValue("shareName")] =
        flutter::EncodableValue(share_name);
    entry[flutter::EncodableValue("portName")] =
        flutter::EncodableValue(port_name);
    entry[flutter::EncodableValue("driverName")] =
        flutter::EncodableValue(driver_name);
    entry[flutter::EncodableValue("isShared")] =
        flutter::EncodableValue(is_shared);
    entry[flutter::EncodableValue("isOffline")] =
        flutter::EncodableValue(is_offline);
    entry[flutter::EncodableValue("isDefault")] =
        flutter::EncodableValue(is_default);
    entry[flutter::EncodableValue("status")] =
        flutter::EncodableValue(static_cast<int>(info.Status));
    entry[flutter::EncodableValue("jobCount")] =
        flutter::EncodableValue(static_cast<int>(info.cJobs));
    result_list.push_back(flutter::EncodableValue(entry));
  }

  return result_list;
}

flutter::EncodableMap HandleSendRawBytes(const flutter::EncodableMap& args) {
  flutter::EncodableMap res;

  std::string printer_name;
  std::string doc_name = "ON-PAR TSPL Etiket";
  std::vector<uint8_t> bytes;

  auto it_name = args.find(flutter::EncodableValue("printerName"));
  if (it_name != args.end()) {
    if (const auto* s = std::get_if<std::string>(&it_name->second)) {
      printer_name = *s;
    }
  }
  auto it_doc = args.find(flutter::EncodableValue("documentName"));
  if (it_doc != args.end()) {
    if (const auto* s = std::get_if<std::string>(&it_doc->second)) {
      if (!s->empty()) doc_name = *s;
    }
  }
  auto it_bytes = args.find(flutter::EncodableValue("bytes"));
  if (it_bytes != args.end()) {
    if (const auto* b = std::get_if<std::vector<uint8_t>>(&it_bytes->second)) {
      bytes = *b;
    }
  }

  std::string resolved_by = "explicit";

  auto put_resolution = [&]() {
    res[flutter::EncodableValue("resolvedPrinterName")] =
        flutter::EncodableValue(printer_name);
    res[flutter::EncodableValue("resolvedBy")] =
        flutter::EncodableValue(resolved_by);
  };

  auto make_fail = [&](const std::string& stage, DWORD err) {
    const std::string msg = FormatWin32Error(err);
    std::string log = "[OnPar RAW] HATA stage=" + stage + " printer=\"" +
                      printer_name + "\" GetLastError=" + std::to_string(err) +
                      " " + msg + "\n";
    OutputDebugStringW(Utf8ToWide(log).c_str());
    put_resolution();
    res[flutter::EncodableValue("ok")] = flutter::EncodableValue(false);
    res[flutter::EncodableValue("printerName")] =
        flutter::EncodableValue(printer_name);
    res[flutter::EncodableValue("bytesWritten")] = flutter::EncodableValue(0);
    res[flutter::EncodableValue("jobId")] = flutter::EncodableValue(0);
    res[flutter::EncodableValue("win32Error")] =
        flutter::EncodableValue(static_cast<int>(err));
    res[flutter::EncodableValue("stage")] = flutter::EncodableValue(stage);
    res[flutter::EncodableValue("errorMessage")] =
        flutter::EncodableValue(msg);
    return res;
  };

  // Boş ad: OpenPrinterW'yu boş adla ÇAĞIRMA; termal anahtar kelime -> varsayılan yazıcı ile çöz.
  if (printer_name.empty()) {
    printer_name = ResolveThermalPrinterNameUtf8(&resolved_by);
    if (printer_name.empty()) {
      resolved_by = "none";
      return make_fail("resolve_printer_name", ERROR_INVALID_PRINTER_NAME);
    }
  }
  if (bytes.empty()) {
    return make_fail("validate_bytes", ERROR_INVALID_PARAMETER);
  }

  std::wstring w_printer = Utf8ToWide(printer_name);
  std::wstring w_doc = Utf8ToWide(doc_name);
  std::wstring w_datatype = L"RAW";

  HANDLE hPrinter = nullptr;
  if (!OpenPrinterW(const_cast<LPWSTR>(w_printer.c_str()), &hPrinter,
                    nullptr) ||
      hPrinter == nullptr) {
    return make_fail("OpenPrinterW", GetLastError());
  }

  DOC_INFO_1W doc_info{};
  doc_info.pDocName = const_cast<LPWSTR>(w_doc.c_str());
  doc_info.pOutputFile = nullptr;
  doc_info.pDatatype = const_cast<LPWSTR>(w_datatype.c_str());

  DWORD job_id =
      StartDocPrinterW(hPrinter, 1, reinterpret_cast<LPBYTE>(&doc_info));
  if (job_id == 0) {
    DWORD err = GetLastError();
    ClosePrinter(hPrinter);
    return make_fail("StartDocPrinterW", err);
  }

  if (!StartPagePrinter(hPrinter)) {
    DWORD err = GetLastError();
    EndDocPrinter(hPrinter);
    ClosePrinter(hPrinter);
    return make_fail("StartPagePrinter", err);
  }

  DWORD written = 0;
  BOOL write_ok = WritePrinter(hPrinter, bytes.data(),
                               static_cast<DWORD>(bytes.size()), &written);
  DWORD write_err = write_ok ? 0 : GetLastError();

  EndPagePrinter(hPrinter);
  EndDocPrinter(hPrinter);
  ClosePrinter(hPrinter);

  if (!write_ok || written < bytes.size()) {
    return make_fail("WritePrinter", write_err);
  }

  put_resolution();
  res[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
  res[flutter::EncodableValue("printerName")] =
      flutter::EncodableValue(printer_name);
  res[flutter::EncodableValue("bytesWritten")] =
      flutter::EncodableValue(static_cast<int>(written));
  res[flutter::EncodableValue("jobId")] =
      flutter::EncodableValue(static_cast<int>(job_id));
  res[flutter::EncodableValue("win32Error")] = flutter::EncodableValue(0);
  res[flutter::EncodableValue("stage")] = flutter::EncodableValue("completed");
  res[flutter::EncodableValue("errorMessage")] = flutter::EncodableValue("");
  return res;
}

int ExtractComNumber(const std::string& port) {
  if (port.size() > 3 && (port[0] == 'C' || port[0] == 'c') &&
      (port[1] == 'O' || port[1] == 'o') &&
      (port[2] == 'M' || port[2] == 'm')) {
    try {
      return std::stoi(port.substr(3));
    } catch (...) {
      return 9999;
    }
  }
  return 9999;
}

flutter::EncodableList HandleListSerialPorts() {
  struct PortEntry {
    std::string port;
    std::string device;
  };
  std::vector<PortEntry> ports;

  HKEY hKey = nullptr;
  if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L"HARDWARE\\DEVICEMAP\\SERIALCOMM", 0,
                    KEY_READ, &hKey) == ERROR_SUCCESS) {
    DWORD index = 0;
    wchar_t value_name[256];
    BYTE data[256];
    while (true) {
      DWORD value_name_len = 256;
      DWORD data_len = sizeof(data);
      DWORD type = 0;
      LONG status = RegEnumValueW(hKey, index, value_name, &value_name_len,
                                  nullptr, &type, data, &data_len);
      if (status != ERROR_SUCCESS) {
        break;
      }
      if (type == REG_SZ && data_len >= sizeof(wchar_t)) {
        std::wstring port_w(reinterpret_cast<wchar_t*>(data));
        std::string port_utf8 = WideToUtf8(port_w.c_str());
        std::string dev_utf8 = WideToUtf8(value_name);
        if (!port_utf8.empty()) {
          ports.push_back({port_utf8, dev_utf8});
        }
      }
      ++index;
    }
    RegCloseKey(hKey);
  }

  std::sort(ports.begin(), ports.end(), [](const PortEntry& a, const PortEntry& b) {
    int na = ExtractComNumber(a.port);
    int nb = ExtractComNumber(b.port);
    if (na != nb) return na < nb;
    return a.port < b.port;
  });

  flutter::EncodableList list;
  for (const auto& p : ports) {
    flutter::EncodableMap m;
    m[flutter::EncodableValue("port")] = flutter::EncodableValue(p.port);
    m[flutter::EncodableValue("device")] = flutter::EncodableValue(p.device);
    list.push_back(flutter::EncodableValue(m));
  }
  return list;
}

}  // namespace

WindowsHardwareBridge::WindowsHardwareBridge(
    flutter::BinaryMessenger* messenger, HWND hwnd)
    : hwnd_(hwnd) {
  channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "com.onpar/windows_hardware",
          &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "listPrinters") {
          result->Success(flutter::EncodableValue(HandleListPrinters()));
          return;
        }
        if (method == "sendRawBytes") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("INVALID_ARGS", "Expected map arguments");
            return;
          }
          result->Success(flutter::EncodableValue(HandleSendRawBytes(*args)));
          return;
        }
        if (method == "listSerialPorts") {
          result->Success(flutter::EncodableValue(HandleListSerialPorts()));
          return;
        }
        if (method == "openSerialPort") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("INVALID_ARGS", "Expected map arguments");
            return;
          }
          result->Success(
              flutter::EncodableValue(HandleOpenSerialPort(*args)));
          return;
        }
        if (method == "closeSerialPort") {
          result->Success(flutter::EncodableValue(HandleCloseSerialPort()));
          return;
        }
        if (method == "pickOpenFile") {
          // Toptancı fiyat listesi (.csv/.xlsx) veya kind="invoice" ile fatura
          // (.xml/.pdf/.jpg/.png) seçimi. Modal ortak diyalog,
          // pencere sahibi olarak UI thread'inde açılmak ZORUNDADIR (ağ/seri işlem değildir).
          std::wstring title = L"Dosya Se\u00E7";
          bool invoice = false;
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            auto it = args->find(flutter::EncodableValue("title"));
            if (it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&it->second)) {
                title = Utf8ToWide(*s);
              }
            }
            auto it_kind = args->find(flutter::EncodableValue("kind"));
            if (it_kind != args->end()) {
              const auto* s = std::get_if<std::string>(&it_kind->second);
              invoice = s && *s == "invoice";
            }
          }
          std::vector<wchar_t> path_buf(32768, L'\0');
          const wchar_t invoice_filter[] =
              L"Fatura (*.xml;*.pdf;*.jpg;*.png)\0*.xml;*.pdf;*.jpg;*.jpeg;*.png\0"
              L"T\u00FCm Dosyalar (*.*)\0*.*\0\0";
          const wchar_t filter[] =
              L"Fiyat Listesi (*.csv;*.xlsx)\0*.csv;*.xlsx;*.xlsm\0"
              L"T\u00FCm Dosyalar (*.*)\0*.*\0\0";
          OPENFILENAMEW ofn{};
          ofn.lStructSize = sizeof(ofn);
          ofn.hwndOwner = hwnd_;
          ofn.lpstrFilter = invoice ? invoice_filter : filter;
          ofn.lpstrFile = path_buf.data();
          ofn.nMaxFile = static_cast<DWORD>(path_buf.size());
          ofn.lpstrTitle = title.c_str();
          ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR |
                      OFN_EXPLORER;
          flutter::EncodableMap res;
          if (GetOpenFileNameW(&ofn)) {
            res[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
            res[flutter::EncodableValue("path")] =
                flutter::EncodableValue(WideToUtf8(path_buf.data()));
          } else {
            const DWORD dlg_err = CommDlgExtendedError();
            res[flutter::EncodableValue("ok")] = flutter::EncodableValue(false);
            res[flutter::EncodableValue("cancelled")] =
                flutter::EncodableValue(dlg_err == 0);
            res[flutter::EncodableValue("win32Error")] =
                flutter::EncodableValue(static_cast<int64_t>(dlg_err));
            res[flutter::EncodableValue("stage")] =
                flutter::EncodableValue(std::string("GetOpenFileNameW"));
            res[flutter::EncodableValue("errorMessage")] =
                flutter::EncodableValue(
                    dlg_err == 0 ? std::string("Kullanıcı vazgeçti")
                                 : std::string("Ortak dosya diyaloğu hatası: ") +
                                       std::to_string(dlg_err));
          }
          result->Success(flutter::EncodableValue(res));
          return;
        }
        result->NotImplemented();
      });
}

WindowsHardwareBridge::~WindowsHardwareBridge() {
  StopSerialReader();
  channel_.reset();
}

void WindowsHardwareBridge::StopSerialReader() {
  std::lock_guard<std::mutex> lock(serial_lifecycle_mutex_);
  serial_running_.store(false);
  if (serial_handle_ != INVALID_HANDLE_VALUE) {
    CancelIoEx(serial_handle_, nullptr);
    CloseHandle(serial_handle_);
    serial_handle_ = INVALID_HANDLE_VALUE;
  }
  if (serial_thread_.joinable()) {
    serial_thread_.join();
  }
  active_port_name_.clear();
}

flutter::EncodableMap WindowsHardwareBridge::HandleOpenSerialPort(
    const flutter::EncodableMap& args) {
  std::string port_name;
  int baud_rate = 9600;

  auto it_port = args.find(flutter::EncodableValue("portName"));
  if (it_port != args.end()) {
    if (const auto* s = std::get_if<std::string>(&it_port->second)) {
      port_name = *s;
    }
  }
  auto it_baud = args.find(flutter::EncodableValue("baudRate"));
  if (it_baud != args.end()) {
    if (const auto* i = std::get_if<int>(&it_baud->second)) {
      if (*i > 0) baud_rate = *i;
    }
  }

  StopSerialReader();

  flutter::EncodableMap res;
  if (port_name.empty()) {
    res[flutter::EncodableValue("ok")] = flutter::EncodableValue(false);
    res[flutter::EncodableValue("win32Error")] =
        flutter::EncodableValue(static_cast<int>(ERROR_INVALID_PARAMETER));
    res[flutter::EncodableValue("errorMessage")] =
        flutter::EncodableValue("COM port adı boş olamaz.");
    return res;
  }

  std::wstring device_path = L"\\\\.\\" + Utf8ToWide(port_name);
  HANDLE hCom = CreateFileW(device_path.c_str(), GENERIC_READ | GENERIC_WRITE,
                            0, nullptr, OPEN_EXISTING, 0, nullptr);
  if (hCom == INVALID_HANDLE_VALUE) {
    DWORD err = GetLastError();
    res[flutter::EncodableValue("ok")] = flutter::EncodableValue(false);
    res[flutter::EncodableValue("portName")] =
        flutter::EncodableValue(port_name);
    res[flutter::EncodableValue("win32Error")] =
        flutter::EncodableValue(static_cast<int>(err));
    res[flutter::EncodableValue("errorMessage")] =
        flutter::EncodableValue(FormatWin32Error(err));
    return res;
  }

  DCB dcb{};
  dcb.DCBlength = sizeof(DCB);
  if (GetCommState(hCom, &dcb)) {
    dcb.BaudRate = static_cast<DWORD>(baud_rate);
    dcb.ByteSize = 8;
    dcb.Parity = NOPARITY;
    dcb.StopBits = ONESTOPBIT;
    dcb.fDtrControl = DTR_CONTROL_ENABLE;
    dcb.fRtsControl = RTS_CONTROL_ENABLE;
    SetCommState(hCom, &dcb);
  }

  COMMTIMEOUTS timeouts{};
  timeouts.ReadIntervalTimeout = 60;
  timeouts.ReadTotalTimeoutMultiplier = 0;
  timeouts.ReadTotalTimeoutConstant = 150;
  timeouts.WriteTotalTimeoutMultiplier = 0;
  timeouts.WriteTotalTimeoutConstant = 500;
  SetCommTimeouts(hCom, &timeouts);
  PurgeComm(hCom, PURGE_RXCLEAR | PURGE_TXCLEAR);

  {
    std::lock_guard<std::mutex> lock(serial_lifecycle_mutex_);
    serial_handle_ = hCom;
    active_port_name_ = port_name;
    serial_running_.store(true);
    serial_thread_ = std::thread(&WindowsHardwareBridge::SerialReaderLoop, this,
                                 hCom, port_name);
  }

  res[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
  res[flutter::EncodableValue("portName")] = flutter::EncodableValue(port_name);
  res[flutter::EncodableValue("baudRate")] = flutter::EncodableValue(baud_rate);
  res[flutter::EncodableValue("win32Error")] = flutter::EncodableValue(0);
  res[flutter::EncodableValue("errorMessage")] = flutter::EncodableValue("");
  return res;
}

flutter::EncodableMap WindowsHardwareBridge::HandleCloseSerialPort() {
  StopSerialReader();
  flutter::EncodableMap res;
  res[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
  return res;
}

void WindowsHardwareBridge::SerialReaderLoop(HANDLE port_handle,
                                             std::string port_name) {
  std::string line_buffer;
  char chunk[256];

  auto flush_line = [&]() {
    while (!line_buffer.empty() &&
           (line_buffer.back() == '\r' || line_buffer.back() == '\n' ||
            line_buffer.back() == ' ')) {
      line_buffer.pop_back();
    }
    size_t start = 0;
    while (start < line_buffer.size() &&
           (line_buffer[start] == '\r' || line_buffer[start] == '\n' ||
            line_buffer[start] == ' ')) {
      ++start;
    }
    if (start > 0) {
      line_buffer.erase(0, start);
    }
    if (line_buffer.size() >= 3) {
      {
        std::lock_guard<std::mutex> qlock(queue_mutex_);
        pending_scans_.push({port_name, line_buffer});
      }
      if (hwnd_ != nullptr) {
        PostMessageW(hwnd_, kWmOnParSerialBarcode, 0, 0);
      }
    }
    line_buffer.clear();
  };

  while (serial_running_.load()) {
    DWORD bytes_read = 0;
    BOOL ok = ReadFile(port_handle, chunk, sizeof(chunk), &bytes_read, nullptr);
    if (!ok) {
      if (!serial_running_.load()) break;
      Sleep(50);
      continue;
    }

    if (bytes_read == 0) {
      // Idle read timeout (~150ms): flush buffered barcode even if scanner omitted CR/LF
      if (line_buffer.size() >= 3) {
        flush_line();
      }
      continue;
    }

    for (DWORD i = 0; i < bytes_read; ++i) {
      char c = chunk[i];
      if (c == '\r' || c == '\n') {
        if (!line_buffer.empty()) {
          flush_line();
        }
      } else if (static_cast<unsigned char>(c) >= 32 || c == 0x1D) {
        line_buffer.push_back(c);
        if (line_buffer.size() > 512) {
          flush_line();
        }
      }
    }
  }
}

void WindowsHardwareBridge::DrainSerialBarcodesOnUiThread() {
  if (!channel_) return;
  std::queue<SerialScanMessage> local;
  {
    std::lock_guard<std::mutex> qlock(queue_mutex_);
    std::swap(local, pending_scans_);
  }

  while (!local.empty()) {
    const auto& msg = local.front();
    flutter::EncodableMap payload;
    payload[flutter::EncodableValue("port")] =
        flutter::EncodableValue(msg.port);
    payload[flutter::EncodableValue("payload")] =
        flutter::EncodableValue(msg.payload);
    channel_->InvokeMethod(
        "onSerialBarcode",
        std::make_unique<flutter::EncodableValue>(payload));
    local.pop();
  }
}
