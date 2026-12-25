<div align="center">

<img src="assets/app_icon.png" alt="Bathware & Ceramic ERP Logo" width="104" style="border-radius: 16px;" />

# Bathware & Ceramic Shop ERP & POS

**Production Offline-First Enterprise ERP, Inventory Control & Multi-Terminal POS Suite built with Flutter & Firebase**

[![Live Demo](https://img.shields.io/badge/Live_Demo-bathware--erp--pos.web.app-C4161C?style=for-the-badge&logo=firebase&logoColor=white)](https://bathware-erp-pos.web.app)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.14+-0175C2?style=for-the-badge&logo=dart&logoColor=white)](https://dart.dev)
[![Firebase](https://img.shields.io/badge/Firebase-Firestore_&_Hosting-FFCA28?style=for-the-badge&logo=firebase&logoColor=black)](https://firebase.google.com)

![Platforms](https://img.shields.io/badge/Platforms-Windows_%7C_Web_%7C_Android_%7C_iOS-18181B?style=flat-square)
![Storage](https://img.shields.io/badge/Storage-SQLite_WAL_+_LocalStorage_+_Firestore-059669?style=flat-square)
![Auth](https://img.shields.io/badge/Security-PBKDF2--HMAC--SHA256_+_Role_Isolation-2563EB?style=flat-square)
![License](https://img.shields.io/badge/License-All_Rights_Reserved_(Portfolio_Only)-DC2626?style=flat-square)

[Live Demo](#-live-web-demo) •
[Engineering Highlights](#-engineering-highlights) •
[Key Modules](#-key-modules) •
[Architecture](#-system-architecture) •
[POS Shortcuts](#-pos-keyboard-shortcuts) •
[Quick Start](#-quick-start)

</div>

> [!IMPORTANT]
> **Portfolio & Evaluation Showcase (`All Rights Reserved`):** This public repository is a sanitized demonstration build backed by an isolated sandbox Firebase project (`bathware-erp-pos`). All production client credentials, databases, and commercial deployments are completely separate and private. See [`LICENSE`](LICENSE) for terms.

---

## 🌐 Live Web Demo

Test the live multi-role ERP & POS directly in your browser — pre-loaded with sample ceramic tiles, bathware inventory, custom bathroom packages, bills, customers, suppliers, and daily profit analytics:

> **Live Sandbox URL:** [https://bathware-erp-pos.web.app](https://bathware-erp-pos.web.app)

| Workspace Role | Quick PIN | Email | Password | Access Level |
| :--- | :---: | :--- | :--- | :--- |
| **Admin Panel** | `1234` | `admin@demo.com` | `demo1234` | Full ERP, Dashboard, Stock Valuation, Profit, Packages, Day-End Z-Report, Reports & Settings |
| **Cashier POS** | `5678` | `cashier@demo.com` | `demo1234` | Billing-Only POS, Barcode Checkout, Approval-Gated Returns & Cashier Day-End Summary |

> [!TIP]
> Sign in using either the **Quick PIN Numpad** (supports physical PC Numpad + Enter) or the **Email & Password** toggle.

---

## 🏆 Engineering Highlights

Built for real high-volume ceramic tile & bathware showrooms operating across upstairs management PCs and downstairs cashier counters:

- **Zero-Downtime Offline-First Sync Engine:** Native Windows builds persist locally in **SQLite (WAL mode)** while Web builds use browser **`localStorage`**. Incremental timestamp delta sync (`shop_live_sync_service.dart`) keeps Firestore reads minimal and stays resilient during network outages or `HTTP 429` quota backoff without interrupting checkout.
- **Hardware-Aware Printing Pipeline:**
  - **Canon Monochrome Laser (`F166400` / `LBP6030`):** Toner-saving A5/A4 portrait invoices, Sinhala/English terms rendering, optional Customer + Shop Copy (`2x`), and full itemized Day-End Profit Closing Reports.
  - **80mm ESC/POS Thermal Receipt Printers:** Direct raw raster encoding with exact fitted roll height (zero blank paper waste).
  - **Dedicated TSPL Barcode Sticker Printers (`38×25 mm`, `50×30 mm`, `60×40 mm`):** Raw TSPL generation with strict printer-class routing so barcode label jobs **never** misroute to 80mm receipt printers.
- **Upstairs Admin → Downstairs Cashier Cloud Print Queue:** Enqueue invoices or barcode sticker batches remotely from an Admin workstation via Firestore `print_queue` with duplicate-print claiming and automatic printer selection.
- **Role-Isolated Financial Privacy:** Salted **PBKDF2-HMAC-SHA256** (100,000 iterations, 32-byte salt) local auth + strict role isolation so Cashiers never see buying costs, profit margins, or Admin profit columns on Day-End reports.
- **Automated Verification & CI/CD:** Comprehensive unit & widget test suite (`flutter test`) covering checkout, FIFO batch costing, barcode scanning, remote print queues, TSPL encoding, returns reversal, and Day-End reconciliation, automated via GitHub Actions.

---

## ✨ Key Modules

<details open>
<summary><strong>🛒 Point of Sale (POS) & High-Speed Checkout</strong></summary>

- **Tile & Bathware Aware Catalog:** Displays tile sizes (`2x2 ft`, `2x4 ft`, `1x2 ft`), shade/batch codes, rack locations, and full-box + loose-piece availability right on POS cards.
- **Hardware Barcode & Full-Box Scanning:** Distinguishes single-piece labels, full-box barcodes, and batch-specific pricing automatically.
- **Flexible Pricing & Discounts:** Final Unit Price override mode, Per-Piece (`Rs.`) discounts scaling cleanly across bulk quantities (e.g. 100+ tiles), customer loyalty discounts, and whole-bill discounts.
- **Cash & Credit Billing:** Instant walk-in cash checkout (`F8`) or tracked customer credit bills (`F9`) with due dates and dated installment payment logs.
- **WhatsApp A5 PDF e-Bill:** Generates the customer's A5 invoice PDF, copies the file to the Windows clipboard (`Ctrl+V` ready), and opens the customer's WhatsApp chat directly.

</details>

<details>
<summary><strong>📦 FIFO Stock Batches, Split Valuation & Item History</strong></summary>

- **FIFO Batch Costing:** Tracks buying price, selling price, supplier, intake date, and remaining quantities per GRN batch for exact gross/net profit calculation.
- **Split Stock Valuation:** Separates retail & cost inventory valuation across **Total Stock**, **Tiles**, and **Bathware & Hardware**.
- **Item Added & Activity History:** Tracks exact product creation dates, GRN restock timestamps, supplier intake logs, sales, and returns per item.
- **Sequential Barcode Labeling:** Generates unique Code 128 C sequential tags per batch (`38×25 mm`, `50×30 mm`, `60×40 mm` thermal rolls or sheet layouts).
- **Cashier Stock Privacy Toggle:** Admin toggle to display `In Stock` / `Out` on Cashier POS without revealing exact warehouse counts.
- **Multi-Part Product Sets:** Stock and sell individual components (e.g. commode, cistern, seat cover) or complete sets under one catalog entry.

</details>

<details>
<summary><strong>🎁 Custom Packages & Approval-Gated Returns</strong></summary>

- **Hidden-Price Bathroom Packages:** Bundle bathware and tile items under a single package price while deducting exact component stock and hiding internal child prices on customer bills (with an **Admin Bill View** cost/profit breakdown for Admins).
- **Barcode-Scan Item Returns:** Scan returned product/box barcodes directly inside Bills & Invoices to select return quantities.
- **6-Digit Live Admin Approval Codes:** Cashiers require an Admin-generated approval code for returns/cancellations; full reversal restores FIFO stock batches, profit analytics, and customer credit balances.

</details>

<details>
<summary><strong>📊 Admin Dashboard, Expenses & Itemized Day-End Z-Report</strong></summary>

- **True Net Profit Analytics:** Deducts daily showroom expenses (Transport, Utilities, Salaries, Rent, Meals) and damaged-return losses from gross sales profit.
- **Printable Day-End Summary (Z-Report):** Available to both Cashiers and Admins with Cash/Credit reconciliation, credit installment collections, refunds, expenses, and **Net Cash in Drawer**.
- **Admin Canon Final Closing Report:** Prints itemized invoice-by-invoice items, Cost, Profit, and day totals on Canon laser printers (automatically omitted on Cashier printouts).

</details>

---

## 🏗 System Architecture

```mermaid
flowchart LR
    subgraph Clients["Multi-Terminal Clients (Flutter)"]
        A["Upstairs Admin PC<br/>(Windows Desktop)"]
        B["Downstairs Cashier PC<br/>(POS + Canon Laser / 80mm / TSPL)"]
        C["Web Sandbox & Browser Portal<br/>(Flutter Web)"]
    end

    subgraph Local["Offline-First Local Layer"]
        DB["SQLite (WAL) / localStorage<br/>+ PBKDF2-HMAC-SHA256 Auth"]
    end

    subgraph Cloud["Firebase Cloud Layer (Isolated Sandbox)"]
        FS["Cloud Firestore<br/>(Incremental shop_sync & print_queue)"]
        FH["Firebase Hosting<br/>(bathware-erp-pos.web.app)"]
    end

    A --> DB
    B --> DB
    C --> DB
    DB <-->|"Timestamp Delta Sync"| FS
    A -->|"Remote Bill & Label Jobs"| FS
    FS -->|"Auto-Routed Print Listener"| B
    FH --> C
```

---

## ⌨️ POS Keyboard Shortcuts

<details>
<summary><strong>View Full Keyboard & Numpad Shortcuts</strong></summary>

| Shortcut | Action |
| :--- | :--- |
| `F2` or `Ctrl + F` | Focus Product Search / Barcode Scanner Input |
| `Arrow Up / Down` + `Enter` | Browse & Add Product Cards |
| `0-9` / `+` / `-` + `Enter` | Adjust Quantity & Refocus Scanner |
| `F4` | Select Customer |
| `F6` | Add / Edit Whole-Bill Discount |
| `F8` or `Ctrl + Enter` | Cash Checkout |
| `F9` | Credit Bill Checkout |
| `F10` | Add Custom Bathroom Package |
| `F12` or `Ctrl + P` | Print Invoice (or Send to Cashier Printer) |
| `F7` or `Ctrl + W` | Share A5 PDF via WhatsApp e-Bill |
| `Esc` | Close Preview / Clear PIN |

</details>

---

## 🛠 Tech Stack

| Layer | Technology |
| :--- | :--- |
| **Framework** | Flutter (Windows Desktop, Web, Android, iOS) |
| **Language** | Dart 3.14+ |
| **Local Persistence** | SQLite (`sqflite` / `sqflite_common_ffi` WAL mode) + Web `localStorage` |
| **Cloud Sync & Hosting** | Firebase Cloud Firestore (REST API) & Firebase Hosting |
| **Printing & PDF** | `pdf`, `printing`, `file_saver`, Win32 Raw ESC/POS & TSPL Label Engine |
| **Security** | `crypto` (Salted PBKDF2-HMAC-SHA256, Role-Based Access Isolation) |
| **CI/CD** | GitHub Actions (`flutter analyze`, `flutter test`, `flutter build web`, Firebase deploy) |

---

## 🚀 Local Evaluation Setup

```bash
git clone https://github.com/Enivac-Technology/bathware-erp-pos.git
cd bathware-erp-pos
flutter pub get

# Run static analysis & automated tests
flutter analyze --no-fatal-infos
flutter test

# Run locally on Web or Windows
flutter run -d chrome
flutter run -d windows
```

---

## 👨‍💻 Authors & Engineering Credits

- **Naindu Janith** ([@navijani](https://github.com/navijani)) — Creator & Project Lead (**Enivac Technology**)
  - Core ERP & POS architecture, offline-first foundation, initial barcode scanner & receipt/label/settings integration, Flutter Web sandbox deployment (`bathware-erp-pos.web.app`), and GitHub Actions CI/CD pipeline.
- **Thisal Chathnuka** ([@thisal00](https://github.com/thisal00)) — Core Feature & Systems Contributor
  - **Offline Sync & Cloud Resilience:** Two-way live multi-terminal sync, cloud auth coordinator, incremental delta sync eliminating idle Firestore read storms, and `HTTP 429` quota backoff handling.
  - **Printing & Hardware Routing:** Thermal ESC/POS receipt & TSPL barcode printing (`38×25 mm` + quick size picker), remote Admin → Cashier barcode label print queue, strict receipt-vs-label printer routing, Canon F166400 recognition + optional 2x Double Copy, and compact toner-saving A5 Sinhala invoices.
  - **POS, Inventory & Profit Analytics:** Split stock valuation (Tiles vs. Bathware & Hardware), item stock & added-date history, daily shop expenses net-profit engine, per-unit & Final Unit Price POS discounts, barcode-scan item return flow, full Admin bill cancellation reversal, Admin Bill View breakdown, Cashier stock privacy toggle, Quick PIN Numpad, and WhatsApp A5 PDF e-Bill sharing.
  - **Day-End Closing Report:** Printable Cashier & Admin Day-End Z-Report (80mm thermal + full itemized Canon report with Admin-only per-invoice Cost & Profit).

---

<div align="center">

Copyright © 2026 **Enivac Technology** & **Thisal Chathnuka** — All Rights Reserved ([`LICENSE`](LICENSE))

</div>
