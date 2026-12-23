/// Status exposed by the UI. Network replication is handled by DeviceSyncService.
class FirebaseSyncService {
  bool _firebaseInitialized = false;
  bool get isFirebaseInitialized => _firebaseInitialized;
  int dailyReadsUsed = 0;
  int dailyWritesUsed = 0;
  DateTime? lastSyncedAt;
  String syncStatusMessage =
      'Saved locally. Cloud sync runs automatically when internet is available.';

  void recordDeviceSync(DateTime syncedAt, int writes) {
    _firebaseInitialized = true;
    lastSyncedAt = syncedAt;
    dailyWritesUsed += writes;
    syncStatusMessage =
        'Saved on this device and synced to the cloud ($writes record changes).';
  }
}
