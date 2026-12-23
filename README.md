# Star Global Ceramic ERP & POS

Offline-first Flutter ERP for Windows, macOS, Linux, Android and iOS. Local sign-in, inventory, POS, bills, returns, packages, customers, suppliers, credit payments, reports and staff management work without internet. Browser persistence is not supported; use an installed native app.

## First use

1. Open the app. All staff use local accounts; no Firebase login is shown.
2. Enter your administrator email and a password of at least 6 characters to create this device's local administrator account.
3. Add inventory and suppliers, then create cashier accounts under **User & Role Management**. Cashiers access POS only.
4. Sign in using these local accounts after restarting, including without internet.

Local accounts are separate from Firebase accounts. Passwords are stored as salted PBKDF2-HMAC-SHA256 verifiers. Keep the administrator password safe: email password resets are unavailable for local accounts. An administrator can disable an old cashier account and create a replacement using another email.

## Storage and recovery

Business records are stored in `bathware_erp.db` in the operating system's application support directory. Related records and pending sync metadata are saved in one SQLite transaction. A progress bar indicates outstanding writes; wait until it finishes before closing. A red banner reports failed writes. Resolve disk space or permissions and select **Retry saving** to save current data.

If SQLite is unavailable on first use, the app uses `bathware_erp_local.json` with a previous-write `.bak` file. Later launches continue using the fallback file so a newly available SQLite engine cannot hide the saved records. Failed initialization stops startup with an error rather than opening an empty shop.

Back up the entire application support directory with the app closed. On Windows this is normally below `%APPDATA%` in the app's publisher/product directory. Backups contain business data and staff credential verifiers; store them securely. Never edit or delete storage files while the app is running.

This version uses a single device's database. Automatic multi-terminal synchronization and shared local-network storage are not included.

## Automatic cloud sync

Shop operations always save locally first. The app uploads saved record changes in the background after a short delay, retries pending changes every 30 seconds, and retries when the app resumes. Login and staff creation never wait for internet. Connection failures leave changes queued on disk. The status dialog reports offline or cloud configuration errors without blocking shop work.

The app automatically obtains an anonymous Firebase device identity on its first successful connection and saves its refresh token locally. Staff do not create or sign in to a Firebase account. On restart the same device identity is refreshed; a failed refresh never silently creates a different identity.

Changes are replicated per record to `offline_devices/{deviceUid}/tables/{table}/records/{recordId}`. A durable upload journal preserves deletions even if a connection fails part way through a batch. Changes made during an upload remain pending for the next pass. Password verifiers stay on this device; only staff profiles are uploaded. No cloud pull replaces local shop data automatically. This is single-device cloud replication, not concurrent multi-terminal editing or automatic restore to a fresh installation.

### Firebase project setup (once, by the project owner)

1. Deploy the device-owner rules in [firestore.rules](./firestore.rules). With a Firebase CLI account authorized for this project, run `firebase deploy --only firestore:rules --project bathware-erp`.
2. In Firebase Authentication for `bathware-erp`, enable the **Anonymous** sign-in provider. [Firebase authentication reference](https://firebase.google.com/docs/reference/rest/auth/).
3. The supplied rules preserve existing staff access to `users` and `erp_data` while excluding anonymous device identities from those legacy collections. The device namespace is restricted to its owner. Preserve any additional application-specific rules when changing this file. [Firestore rules documentation](https://firebase.google.com/docs/firestore/security/rules-conditions).

This project's Anonymous Authentication and device-owner rules have been enabled and deployed. Live checks verified device authentication, token refresh, upload, read, deletion, and denial of access to other devices and legacy collections. If backend access becomes unavailable later, the local shop remains usable and uploads keep retrying. Back up the application support directory, including the database holding the device identity, to retain access to this device's cloud namespace. Do not run two restored copies concurrently against the same device namespace.

Legacy demonstration logins are disabled in normal installations. A development build can enable them using `--dart-define=ENABLE_DEMO_LOGIN=true`; test stores retain demonstration behavior. Use local accounts for real shop records.

## Development

Run `flutter pub get`, `flutter analyze`, and `flutter test`, then `flutter run -d windows` or another native target. Initial dependencies and build tools may need internet; the installed app works offline.
