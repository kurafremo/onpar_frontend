#ifndef RUNNER_HARDWARE_CHANNEL_H_
#define RUNNER_HARDWARE_CHANNEL_H_

#include <windows.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <atomic>
#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <thread>

// Custom Win32 message posted from the COM serial reader thread to the UI thread
// so Flutter MethodChannel::InvokeMethod always runs on the platform thread.
constexpr UINT kWmOnParSerialBarcode = WM_APP + 0x41;

// Native Windows hardware bridge ("com.onpar/windows_hardware"):
// 1. Win32 EnumPrintersW (Level 2) printer discovery
// 2. Win32 winspool.lib RAW TSPL spooler printing (64-bit aligned DOC_INFO_1W)
// 3. Win32 Registry SERIALCOMM listing + background COM serial barcode reader
class WindowsHardwareBridge {
 public:
  WindowsHardwareBridge(flutter::BinaryMessenger* messenger, HWND hwnd);
  ~WindowsHardwareBridge();

  // Called by FlutterWindow::MessageHandler on kWmOnParSerialBarcode.
  void DrainSerialBarcodesOnUiThread();

 private:
  void StopSerialReader();
  flutter::EncodableMap HandleOpenSerialPort(
      const flutter::EncodableMap& args);
  flutter::EncodableMap HandleCloseSerialPort();
  void SerialReaderLoop(HANDLE port_handle, std::string port_name);

  HWND hwnd_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  std::mutex serial_lifecycle_mutex_;
  std::atomic<bool> serial_running_{false};
  HANDLE serial_handle_{INVALID_HANDLE_VALUE};
  std::string active_port_name_;
  std::thread serial_thread_;

  std::mutex queue_mutex_;
  struct SerialScanMessage {
    std::string port;
    std::string payload;
  };
  std::queue<SerialScanMessage> pending_scans_;
};

#endif  // RUNNER_HARDWARE_CHANNEL_H_
