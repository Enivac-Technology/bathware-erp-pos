  // Invoice jobs use a per-job portrait DEVMODE validated by the actual driver.
  // Keep private Canon CAPT data and the configured A5/A4 paper selection.
  DEVMODE* dm = nullptr;
  if (!printer.empty() && name.rfind("Invoice ", 0) == 0) {
    auto queueName = fromUtf8(printer);
    HANDLE queue = nullptr;
    if (!OpenPrinterW(queueName.data(), &queue, nullptr)) {
      printing->onCompleted(this, false, "Cannot open the invoice printer");
      return false;
    }
    const auto size = DocumentPropertiesW(nullptr, queue, queueName.data(),
        nullptr, nullptr, 0);
    if (size <= 0) {
      ClosePrinter(queue);
      printing->onCompleted(this, false, "Cannot read invoice printer settings");
      return false;
    }
    dm = static_cast<DEVMODE*>(GlobalAlloc(GPTR, static_cast<SIZE_T>(size)));
    if (!dm || DocumentPropertiesW(nullptr, queue, queueName.data(), dm,
        nullptr, DM_OUT_BUFFER) != IDOK) {
      GlobalFree(dm);
      ClosePrinter(queue);
      printing->onCompleted(this, false, "Cannot load validated printer settings");
      return false;
    }
    dm->dmFields |= DM_ORIENTATION;
    dm->dmOrientation = DMORIENT_PORTRAIT;
    const auto valid = DocumentPropertiesW(nullptr, queue, queueName.data(),
        dm, dm, DM_IN_BUFFER | DM_OUT_BUFFER);
    ClosePrinter(queue);
    if (valid != IDOK || dm->dmOrientation != DMORIENT_PORTRAIT) {
      GlobalFree(dm);
      printing->onCompleted(this, false, "The printer driver rejected portrait orientation");
      return false;
    }
  } else if (!usePrinterSettings) {
    const auto extra = printer.empty() ? 0 : DeviceCapabilities(
        fromUtf8(printer).c_str(), nullptr, DC_EXTRA, nullptr, nullptr);
    const auto allocation = sizeof(DEVMODE) + (extra > 0 ? extra : 0);
    dm = static_cast<DEVMODE*>(GlobalAlloc(GPTR, allocation));
    if (!dm) {
      printing->onCompleted(this, false, "Cannot allocate printer settings");
      return false;
    }
    dm->dmSize = static_cast<WORD>(sizeof(DEVMODE));
    dm->dmDriverExtra = static_cast<WORD>(extra > 0 ? extra : 0);
    dm->dmFields = DM_ORIENTATION | DM_PAPERSIZE | DM_PAPERLENGTH | DM_PAPERWIDTH;
    dm->dmOrientation = width > height ? DMORIENT_LANDSCAPE : DMORIENT_PORTRAIT;
    dm->dmPaperWidth = static_cast<short>(round((width > height ? height : width) * 254 / pdfDpi));
    dm->dmPaperLength = static_cast<short>(round((width > height ? width : height) * 254 / pdfDpi));
  }

