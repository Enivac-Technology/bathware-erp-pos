<div align="center">

<img src="assets/star_global_logo.jpg" alt="Bathware & Ceramic ERP Logo" width="110" style="border-radius: 16px;" />

# Bathware & Ceramic Shop ERP & POS

**Offline-first Enterprise ERP, Inventory Control & Point-of-Sale Suite built with Flutter & Firebase**

[![Live Demo](https://img.shields.io/badge/Live_Demo-bathware--erp--pos.web.app-C4161C?style=for-the-badge&logo=firebase&logoColor=white)](https://bathware-erp-pos.web.app)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.14+-0175C2?style=for-the-badge&logo=dart&logoColor=white)](https://dart.dev)
[![Firebase](https://img.shields.io/badge/Firebase-Firestore_&_Hosting-FFCA28?style=for-the-badge&logo=firebase&logoColor=black)](https://firebase.google.com)

![Platforms](https://img.shields.io/badge/Platforms-Windows_%7C_Web_%7C_Android_%7C_iOS_%7C_macOS_%7C_Linux-18181B?style=flat-square)
![Storage](https://img.shields.io/badge/Storage-SQLite_WAL_+_LocalStorage_+_Firestore-059669?style=flat-square)
![Auth](https://img.shields.io/badge/Security-PBKDF2--HMAC--SHA256_+_Role_Isolation-2563EB?style=flat-square)

[Live Demo](#-live-web-demo) •
[Key Features](#-key-features) •
[Architecture](#-system-architecture) •
[POS Shortcuts](#-pos-keyboard-shortcuts) •
[Quick Start](#-quick-start)

</div>

---

## 🌐 Live Web Demo

Experience the full ERP & POS directly in your browser — pre-loaded with sample ceramic tiles, bathware inventory, custom bathroom packages, bills, customers, suppliers, and daily profit analytics:

> **Demo URL:** [https://bathware-erp-pos.web.app](https://bathware-erp-pos.web.app)

| Workspace Role | Quick PIN | Email | Password | Access Level |
| :--- | :---: | :--- | :--- | :--- |
| **Admin Panel** | `1234` | `admin@demo.com` | `demo1234` | Full ERP, Dashboard, Stock, Profit, Packages, Reports & Settings |
| **Cashier POS** | `5678` | `cashier@demo.com` | `demo1234` | Billing-Only POS, Barcode Checkout & Approval-Gated Returns |

> [!TIP]
> You can sign in using either the **Quick PIN Numpad** or **Email & Password** toggle on the login screen.

---

## ✨ Key Features

Click any section below to explore the modules built into the suite:

<details open>
<summary><strong>🛒 Point of Sale (POS) & High-Speed Billing</strong></summary>

- **Tile & Bathware Aware POS:** Displays tile size (`2x2 ft`, `2x4 ft`, `1x2 ft`), shade batch, rack location, and box/loose-piece stock right on product cards.
- **Barcode & Box Scanning:** Scan individual item barcodes or full-box barcodes with automatic quantity deduction.
- **Flexible Discounts:** Per-item discounts, Final Unit Price override mode, customer loyalty discounts, and bill-level discounts.
- **Cash & Credit Billing:** Instant walk-in cash checkout (`F8`) or customer credit bills (`F9`) with due dates and partial payment history tracking.
- **Toner-Saving A5 Invoices & WhatsApp e-Bill:** Generates crisp A5 PDF invoices, supports thermal receipt printers, and shares e-Bills via WhatsApp.

</details>

<details>
<summary><strong>📦 Inventory, Stock Batches & Sequential Barcode Labels</strong></summary>

- **FIFO / Batch Costing:** Tracks buying price, selling price, supplier, and remaining quantities per intake batch for accurate profit valuation.
- **Split Stock Valuation:** Separates inventory valuation across **Tiles** vs **Bathware / Hardware**.
- **Sequential Box & Item Labeling:** Prints thermal (`38x25 mm` and custom sizes) or sheet barcode labels with sequential numbering per product.
- **Low-Stock Alerts & Cashier Stock Privacy:** Real-time low-stock indicators plus an optional switch to hide exact piece counts from Cashier POS screens.
- **Multi-Part Products:** Supports products composed of separately stocked components.

</details>

<details>
<summary><strong>🎁 Custom Packages & Role-Based Returns</strong></summary>

- **Bathroom Suite Packages:** Bundle multiple bathware/tile items under a single package price while automatically deducting each component's stock on sale (hiding individual unit prices on the customer receipt).
- **Approval-Gated Cashier Returns:** Cashiers can process item-by-item barcode returns or bill cancellations only with a live **6-digit Admin Approval Code**.
- **Full Reversal Engine:** Cancelling or returning items reverses stock batches, profit calculations, and customer credit balances cleanly.

</details>

<details>
<summary><strong>📊 Admin Dashboard, Profit Analytics & Daily Expenses</strong></summary>

- **Live Gross & Net Profit:** Automatically deducts daily showroom expenses (Transport, Utilities, Salaries, Tea/Meals, Rent) from gross sales profit.
- **Itemized Day-End Summary:** Printable end-of-day report with per-invoice item breakdowns, cost, profit, and totals (visible only to Admins).
- **Customer Credits & Supplier Payables:** Tracks overdue customer credit balances and upcoming supplier payment reminders with installment logs.

</details>

<details>
<summary><strong>🔄 Offline-First Multi-Terminal Sync & Remote Print Queue</strong></summary>

- **100% Offline-Capable:** Native builds persist all records in local **SQLite (WAL mode)** with automatic JSON fallback; Web builds persist to browser **`localStorage`**.
- **Incremental Cloud Sync:** Replicates changes across terminals via Cloud Firestore using incremental timestamp queries to stay comfortably within Firebase's free Spark tier.
- **Upstairs Admin → Downstairs Cashier Remote Printing:** Send invoices and barcode labels from an Admin PC directly to the Cashier printer terminal via Firestore `print_queue`.

</details>

<details>
<summary><strong>🔐 Local Security & Role Isolation</strong></summary>

- **Salted PBKDF2-HMAC-SHA256:** Passwords and Quick PINs are hashed with 100,000 PBKDF2 iterations and 32-byte cryptographic salts.
- **Strict Role Separation:** Cashiers are isolated to POS billing and cannot view cost prices, profit reports, or modify stock.
- **Master Recovery & PIN Reset:** Built-in Super Admin account management and recovery key support.

</details>

---

## 🏗 System Architecture

```mermaid
flowchart LR
    subgraph Clients["Terminals (Flutter)"]
        A["Upstairs Admin PC<br/>(Windows / Desktop)"]
        B["Downstairs Cashier PC<br/>(POS + Thermal / A5 Printer)"]
        C["Browser & Mobile Portal<br/>(Flutter Web / Phone Viewer)"]
    end

    subgraph Local["Offline-First Local Layer"]
        DB["SQLite (WAL) / localStorage<br/>+ PBKDF2 Local Auth"]
    end

    subgraph Cloud["Firebase Backend"]
        FS["Cloud Firestore<br/>(shop_sync & print_queue)"]
        FH["Firebase Hosting<br/>(bathware-erp-pos.web.app)"]
    end

    A --> DB
    B --> DB
    C --> DB
    DB <-->|"Incremental Delta Sync"| FS
    A -->|"Remote Print Jobs"| FS
    FS -->|"Auto Print Listener"| B
    FH --> C
```

---

## ⌨️ POS Keyboard Shortcuts

<details>
<summary><strong>View Full Keyboard & Numpad Shortcuts</strong></summary>

| Shortcut | Action |
| :--- | :--- |
| `F2` or `Ctrl + F` | Focus Product Search / Barcode Scanner Box |
| `Arrow Up / Down` + `Enter` | Browse & Add Product Cards |
| `0-9` / `+` / `-` + `Enter` | Adjust Quantity & Refocus Search |
| `F4` | Select Customer |
| `F6` | Add / Edit Bill Discount |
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
| **Framework** | Flutter (Windows, Web, Android, iOS, macOS, Linux) |
| **Language** | Dart 3.14+ |
| **Local Persistence** | SQLite (`sqflite` / `sqflite_common_ffi` WAL mode) + Web `localStorage` |
| **Cloud Sync & Hosting** | Firebase Cloud Firestore (REST API) & Firebase Hosting |
| **Printing & PDF** | `pdf`, `printing`, `file_saver`, Native Windows Win32 Receipt & TSPL Barcode Printing |
| **Cryptography** | `crypto` (Salted PBKDF2-HMAC-SHA256) |

---

## 🚀 Quick Start

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart `^3.14.0`)
- [Firebase CLI](https://firebase.google.com/docs/cli) & FlutterFire CLI (optional, for connecting your own Firebase project)

### 1. Clone & Install Dependencies
```bash
git clone https://github.com/Enivac-Technology/bathware-erp-pos.git
cd bathware-erp-pos
flutter pub get
```

### 2. Run Locally
```bash
# Windows Desktop
flutter run -d windows

# Web (Chrome)
flutter run -d chrome

# Run Unit & Widget Tests
flutter test
```

### 3. Connect Your Own Firebase Project (Production Setup)
1. Create a Firebase project in the [Firebase Console](https://console.firebase.google.com/) and enable **Cloud Firestore** and **Authentication → Anonymous**.
2. Configure FlutterFire for your project:
   ```bash
   flutterfire configure --project=<your-firebase-project-id>
   ```
3. Deploy Firestore rules and Hosting:
   ```bash
   flutter build web --release
   firebase deploy --project <your-firebase-project-id> --only firestore:rules,hosting
   ```
4. Set a private **Shop Sync ID** in **Settings → Station & Printer** on your shop PCs.

---

<div align="center">

Built with ❤️ by **Enivac Technology**

</div>
