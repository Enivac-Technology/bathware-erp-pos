========================================================================
  STAR GLOBAL CERAMIC - BATHWARE SHOP ERP & POS (PRODUCTION LIVE PACK)
========================================================================

1. WINDOWS PC INSTALLATION (Upstairs Admin PC & Downstairs Cashier PC)
------------------------------------------------------------------------
- Recommended (1-Click App Installer - behaves like a standard Windows app):
    Double-click: StarGlobalCeramic_ERP_Setup.exe
    -> Installs automatically with official Star Global Ceramic icon
    -> Creates Desktop Icon, Start Menu entry & Installed Apps entry
    -> Safe for updates: preserves all existing local bills, stock & staff
- Portable Backup ZIP (no installer needed):
    Extract StarGlobalCeramic_ERP_Windows_Live.zip & run bathware_shop_erp.exe

2. LIVE PHONE / BROWSER MONITOR (Android, iPhone, Tablet, PC)
------------------------------------------------------------------------
- Live Web URL: https://bathware-erp-pos.web.app
  (Open in Chrome/Safari -> Tap "Add to Home Screen" for a mobile app icon)
- Offline/Direct HTML Launcher: StarGlobalCeramic_Phone_Live.html

3. DEMO LOGIN CREDENTIALS & QUICK PINS
------------------------------------------------------------------------
- Shop Sync ID:  star_global_main (change to a private ID in production)
- Demo Admin:
    Email:       admin@demo.com
    Password:    demo1234
    Quick PIN:   1234
- Demo Cashier:
    Email:       cashier@demo.com
    Password:    demo1234
    Quick PIN:   5678
- Update Super Admin Email / Password / PIN or generate Master Recovery Key:
    Settings -> Super Admin Account & Recovery
- Quick PIN Screen supports full PC Numpad (0-9, Backspace, Esc, Enter)

4. UPSTAIRS ADMIN -> DOWNSTAIRS CASHIER PRINT SETUP (MANUAL PRINT ONLY)
------------------------------------------------------------------------
- Downstairs Cashier PC (Connected to Canon LBP6030 / Thermal Printer):
    Settings -> Station & Printer -> Enable "This PC has the printer"
    & "Auto Silent Print" (select printer & keep Canon driver on A5 Portrait)
- Upstairs Admin PC (No local printer):
    Settings -> Station & Printer -> Disable "This PC is the Cashier Printer Terminal"
    -> Completing a bill NEVER auto-prints downstairs
    -> Bill prints downstairs ONLY when Admin clicks "Send / Print at Cashier" (or F12/Ctrl+P)
    -> Barcode stickers printed from Upstairs Inventory also support "Send to Cashier Printer"
- Both PCs must share the same Shop Sync ID (star_global_main).

5. FAST POS KEYBOARD + MOUSE SHORTCUTS
------------------------------------------------------------------------
- Type Product Name / Scan Barcode + Enter : Open Quantity / Add Item
- Arrow Keys (Up/Down) + Enter             : Browse & Add Product Cards
- Qty Dialog (0-9 / Up / Down / + / -)     : Adjust Qty + Enter adds & refocuses Search
- F2 or Ctrl + F                           : Focus Search / Barcode Box
- F4                                       : Select Customer
- F6                                       : Add / Edit Bill Discount
- F8 or Ctrl + Enter                       : Cash Checkout (Enter saves walk-in cash)
- F9                                       : Credit Bill Checkout
- F10                                      : Add Custom Package
- Invoice Preview: F12 / Ctrl+P (Print) | F7 / Ctrl+W (WhatsApp e-Bill) | Esc (Close)

6. COMPLETE PRODUCTION FEATURES INCLUDED
------------------------------------------------------------------------
- Toner-saving pure white A5 invoice + crisp 432 DPI Nirmala UI Sinhala Terms
- Zero-emoji PDF sanitizer (no black tofu boxes on bills/receipts/labels)
- Customer WhatsApp e-Bill share (auto Sri Lankan +94 formatting) & Save PDF
- Daily Expenses tracker (Transport, Tea, Rent, Utilities, Salaries)
  -> Auto-deducted for live Gross Profit & True Net Profit on PC & Phone
- Cashier-safe Barcode Sticker Printer (no buying price or stock edits)
- Tile size & shade shown directly on POS cards (+ optional Cashier stock-count hide switch in Settings)
- Direct Admin Cancel Bill & partial Item Return (full reversal of stock, batches, profit & credit due)
- Saved Tile Sizes quick-picker (add & reuse sizes when adding/editing tiles)
- Cashier Item-by-Item Return & Full Cancel with 6-digit Admin Approval Code
  (Live Approval Codes also shown on Admin PC & Phone Web App)
- Windows Single-Instance Guard + SQLite WAL/busy-retry + Full Spam Protection
- Free Firebase Spark Cloud Sync (~9,000 reads/day vs 50,000/day free limit; Rs. 0/month)
  -> Incremental delta queries + idle pause + clear "QUOTA LIMIT (429)" status (never lies "Offline")
========================================================================
