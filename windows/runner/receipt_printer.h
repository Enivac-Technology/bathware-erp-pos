#ifndef RUNNER_RECEIPT_PRINTER_H_
#define RUNNER_RECEIPT_PRINTER_H_

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <memory>

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateReceiptPrinterChannel(flutter::BinaryMessenger* messenger, HWND window_handle);

void RemoveReceiptTrayIcon(HWND window_handle);

#endif
