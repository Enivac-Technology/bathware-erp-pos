#include "receipt_printer.h"
#include "resource.h"

#include <windows.h>
#include <mmsystem.h>
#include <shellapi.h>
#include <winspool.h>
#include <algorithm>
#include <string>
#include <vector>

namespace {

constexpr UINT kTrayIconId = 1001;
constexpr UINT kTrayCallbackMessage = WM_APP + 42;
bool g_tray_added = false;

std::wstring Utf8ToWide(const std::string& text) {
  if (text.empty()) return L"";
  const auto count = MultiByteToWideChar(CP_UTF8, 0, text.data(),
      static_cast<int>(text.size()), nullptr, 0);
  std::wstring value(count, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
      value.data(), count);
  return value;
}

bool ShowDesktopPrintNotification(HWND window_handle,
                                  const std::string& title,
                                  const std::string& body) {
  if (!PlaySoundW(L"SystemNotification", nullptr, SND_ALIAS | SND_ASYNC)) {
    MessageBeep(MB_ICONASTERISK);
  }
  if (!window_handle) {
    return false;
  }

  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = window_handle;
  nid.uID = kTrayIconId;
  nid.uCallbackMessage = kTrayCallbackMessage;
  nid.hIcon = LoadIconW(GetModuleHandleW(nullptr),
                        MAKEINTRESOURCEW(IDI_APP_ICON));
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_INFO;
  nid.dwInfoFlags = NIIF_INFO;
  wcsncpy_s(nid.szTip, L"Star Global Ceramic ERP", _TRUNCATE);

  const auto w_title = Utf8ToWide(title.empty() ? "Star Global Ceramic ERP" : title);
  const auto w_body = Utf8ToWide(body);
  wcsncpy_s(nid.szInfoTitle, w_title.c_str(), _TRUNCATE);
  wcsncpy_s(nid.szInfo, w_body.c_str(), _TRUNCATE);

  BOOL ok = FALSE;
  if (!g_tray_added) {
    ok = Shell_NotifyIconW(NIM_ADD, &nid);
    if (ok) g_tray_added = true;
  } else {
    ok = Shell_NotifyIconW(NIM_MODIFY, &nid);
    if (!ok) {
      ok = Shell_NotifyIconW(NIM_ADD, &nid);
      if (ok) g_tray_added = true;
    }
  }

  if (IsIconic(window_handle)) {
    FLASHWINFO fwi = {};
    fwi.cbSize = sizeof(FLASHWINFO);
    fwi.hwnd = window_handle;
    fwi.dwFlags = FLASHW_TRAY | FLASHW_TIMERNOFG;
    fwi.uCount = 3;
    fwi.dwTimeout = 0;
    FlashWindowEx(&fwi);
  }
  return ok != FALSE;
}

}  // namespace

void RemoveReceiptTrayIcon(HWND window_handle) {
  if (!g_tray_added || !window_handle) return;
  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = window_handle;
  nid.uID = kTrayIconId;
  Shell_NotifyIconW(NIM_DELETE, &nid);
  g_tray_added = false;
}

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateReceiptPrinterChannel(flutter::BinaryMessenger* messenger,
                            HWND window_handle) {
  auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "bathware_shop_erp/receipt_printer",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([window_handle](const auto& call, auto result) {
    if (call.method_name() == "notifyPrintJob") {
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (!args) {
        result->Error("INVALID_NOTIFICATION", "Missing notification arguments");
        return;
      }
      const auto titleIt = args->find(flutter::EncodableValue("title"));
      const auto bodyIt = args->find(flutter::EncodableValue("body"));
      const auto* title = titleIt == args->end() ? nullptr
          : std::get_if<std::string>(&titleIt->second);
      const auto* body = bodyIt == args->end() ? nullptr
          : std::get_if<std::string>(&bodyIt->second);
      const bool shown = ShowDesktopPrintNotification(
          window_handle,
          title ? *title : "",
          body ? *body : "");
      result->Success(flutter::EncodableValue(shown));
      return;
    }
    if (call.method_name() != "printRaw") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args) {
      result->Error("INVALID_RECEIPT", "Missing receipt arguments");
      return;
    }
    const auto printerIt = args->find(flutter::EncodableValue("printer"));
    const auto dataIt = args->find(flutter::EncodableValue("data"));
    const auto nameIt = args->find(flutter::EncodableValue("name"));
    const auto* printer = printerIt == args->end() ? nullptr
        : std::get_if<std::string>(&printerIt->second);
    const auto* data = dataIt == args->end() ? nullptr
        : std::get_if<std::vector<uint8_t>>(&dataIt->second);
    const auto* name = nameIt == args->end() ? nullptr
        : std::get_if<std::string>(&nameIt->second);
    if (!printer || printer->empty() || !data || data->empty() || !name) {
      result->Error("INVALID_RECEIPT", "Invalid printer or receipt data");
      return;
    }
    auto queue = Utf8ToWide(*printer);
    auto document = Utf8ToWide(*name);
    HANDLE handle = nullptr;
    if (!OpenPrinterW(queue.data(), &handle, nullptr)) {
      result->Error("PRINT_FAILED", "Cannot open receipt printer (Windows error " +
          std::to_string(GetLastError()) + ")");
      return;
    }
    wchar_t datatype[] = L"RAW";
    DOC_INFO_1W info = {document.data(), nullptr, datatype};
    const auto job = StartDocPrinterW(handle, 1, reinterpret_cast<LPBYTE>(&info));
    DWORD error = job ? ERROR_SUCCESS : GetLastError();
    if (job && !StartPagePrinter(handle)) error = GetLastError();
    size_t offset = 0;
    while (job && error == ERROR_SUCCESS && offset < data->size()) {
      DWORD written = 0;
      const auto length = static_cast<DWORD>(
          (std::min)(static_cast<size_t>(16384), data->size() - offset));
      if (!WritePrinter(handle, const_cast<uint8_t*>(data->data() + offset),
                        length, &written)) {
        error = GetLastError();
      } else if (written == 0) {
        error = ERROR_WRITE_FAULT;
      }
      offset += written;
    }
    if (job && error == ERROR_SUCCESS && !EndPagePrinter(handle)) error = GetLastError();
    if (job && error == ERROR_SUCCESS && !EndDocPrinter(handle)) error = GetLastError();
    if (job && error != ERROR_SUCCESS) AbortPrinter(handle);
    ClosePrinter(handle);
    if (error != ERROR_SUCCESS || !job) {
      result->Error("PRINT_FAILED", "Receipt submission failed (Windows error " +
          std::to_string(error) + ")");
      return;
    }
    result->Success(flutter::EncodableValue(true));
  });
  return channel;
}
