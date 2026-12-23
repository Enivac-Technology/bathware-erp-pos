// Application override for printing 5.15.1's unchecked spooler operations.
// Included in a build-directory copy of its Apache-2.0 print_job.cpp.
void PrintJob::writeJob(std::vector<uint8_t> data) {
  auto doc = FPDF_LoadMemDocument64(data.data(), data.size(), nullptr);
  if (!doc) {
    cancelJob("Cannot print a malformed PDF file");
    return;
  }
  const auto pages = FPDF_GetPageCount(doc);
  if (pages < 1) {
    FPDF_CloseDocument(doc);
    cancelJob("The invoice PDF contains no pages");
    return;
  }

  DOCINFO docInfo = {};
  docInfo.cbSize = sizeof(docInfo);
  const auto docName = fromUtf8(documentName);
  docInfo.lpszDocName = docName.c_str();
  const auto jobId = StartDoc(hDC, &docInfo);
  if (jobId <= 0) {
    const auto code = GetLastError();
    FPDF_CloseDocument(doc);
    cancelJob("Windows could not start the print job (error " +
              std::to_string(code) + "). Check the printer connection and driver.");
    return;
  }

  const auto dpiX = static_cast<double>(GetDeviceCaps(hDC, LOGPIXELSX)) / pdfDpi;
  const auto dpiY = static_cast<double>(GetDeviceCaps(hDC, LOGPIXELSY)) / pdfDpi;
  const auto marginLeft = GetDeviceCaps(hDC, PHYSICALOFFSETX);
  const auto marginTop = GetDeviceCaps(hDC, PHYSICALOFFSETY);
  for (int pageNum = 0; pageNum < pages; ++pageNum) {
    auto page = FPDF_LoadPage(doc, pageNum);
    if (!page) {
      FPDF_CloseDocument(doc);
      cancelJob("Cannot load invoice page " + std::to_string(pageNum + 1));
      return;
    }
    if (StartPage(hDC) <= 0) {
      const auto code = GetLastError();
      FPDF_ClosePage(page);
      FPDF_CloseDocument(doc);
      cancelJob("Windows could not start a print page (error " +
                std::to_string(code) + ")");
      return;
    }
    const auto width = static_cast<int>(FPDF_GetPageWidth(page) * dpiX);
    const auto height = static_cast<int>(FPDF_GetPageHeight(page) * dpiY);
    FPDF_RenderPage(hDC, page, -marginLeft, -marginTop, width, height, 0,
                    FPDF_ANNOT | FPDF_PRINTING);
    FPDF_ClosePage(page);
    if (EndPage(hDC) <= 0) {
      const auto code = GetLastError();
      FPDF_CloseDocument(doc);
      cancelJob("Windows rejected a print page (error " +
                std::to_string(code) + ")");
      return;
    }
  }
  FPDF_CloseDocument(doc);
  if (EndDoc(hDC) <= 0) {
    const auto code = GetLastError();
    cancelJob("Windows could not submit the print job (error " +
              std::to_string(code) + ")");
    return;
  }
  DeleteDC(hDC);
  hDC = nullptr;
  GlobalFree(hDevNames);
  hDevNames = nullptr;
  GlobalFree(hDevMode);
  hDevMode = nullptr;
  printing->onCompleted(this, true, "");
}

void PrintJob::cancelJob(const std::string& error) {
  if (hDC) {
    AbortDoc(hDC);
    DeleteDC(hDC);
    hDC = nullptr;
  }
  GlobalFree(hDevNames);
  hDevNames = nullptr;
  GlobalFree(hDevMode);
  hDevMode = nullptr;
  printing->onCompleted(this, false, error);
}

