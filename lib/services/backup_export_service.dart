import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'invoice_settings_service.dart';
import 'local_db_service.dart';

class BackupConfig {
  final bool autoDailyBackup;
  final String customFolderPath;
  final int retentionCount;
  final String? lastBackupDate; // YYYY-MM-DD
  final String? lastBackupAtIso;
  final String? lastBackupFilePath;
  final int? lastBackupRevision;

  const BackupConfig({
    this.autoDailyBackup = true,
    this.customFolderPath = '',
    this.retentionCount = 14,
    this.lastBackupDate,
    this.lastBackupAtIso,
    this.lastBackupFilePath,
    this.lastBackupRevision,
  });

  BackupConfig copyWith({
    bool? autoDailyBackup,
    String? customFolderPath,
    int? retentionCount,
    String? lastBackupDate,
    String? lastBackupAtIso,
    String? lastBackupFilePath,
    int? lastBackupRevision,
  }) => BackupConfig(
    autoDailyBackup: autoDailyBackup ?? this.autoDailyBackup,
    customFolderPath: customFolderPath ?? this.customFolderPath,
    retentionCount: retentionCount ?? this.retentionCount,
    lastBackupDate: lastBackupDate ?? this.lastBackupDate,
    lastBackupAtIso: lastBackupAtIso ?? this.lastBackupAtIso,
    lastBackupFilePath: lastBackupFilePath ?? this.lastBackupFilePath,
    lastBackupRevision: lastBackupRevision ?? this.lastBackupRevision,
  );

  Map<String, dynamic> toMap() => {
    'autoDailyBackup': autoDailyBackup,
    'customFolderPath': customFolderPath,
    'retentionCount': retentionCount,
    'lastBackupDate': lastBackupDate,
    'lastBackupAtIso': lastBackupAtIso,
    'lastBackupFilePath': lastBackupFilePath,
    'lastBackupRevision': lastBackupRevision,
  };

  factory BackupConfig.fromMap(Map<String, dynamic> map) => BackupConfig(
    autoDailyBackup: map['autoDailyBackup'] as bool? ?? true,
    customFolderPath: (map['customFolderPath'] as String? ?? '').trim(),
    retentionCount: ((map['retentionCount'] as num?)?.toInt() ?? 14).clamp(
      3,
      90,
    ),
    lastBackupDate: map['lastBackupDate'] as String?,
    lastBackupAtIso: map['lastBackupAtIso'] as String?,
    lastBackupFilePath: map['lastBackupFilePath'] as String?,
    lastBackupRevision: (map['lastBackupRevision'] as num?)?.toInt(),
  );
}

class BackupExportResult {
  final File file;
  final DateTime createdAt;
  final int totalRecords;

  const BackupExportResult({
    required this.file,
    required this.createdAt,
    required this.totalRecords,
  });
}

class BackupExportService {
  static const storageKey = 'backup_config_v1';

  static Future<BackupConfig> loadConfig(LocalDbService db) async {
    final raw = await db.readSetting(storageKey);
    if (raw == null || raw.isEmpty) return const BackupConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return BackupConfig.fromMap(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const BackupConfig();
  }

  static Future<void> saveConfig(LocalDbService db, BackupConfig config) async {
    await db.writeSetting(storageKey, jsonEncode(config.toMap()));
  }

  static String todayKey([DateTime? now]) {
    final d = (now ?? DateTime.now()).toLocal();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static Future<Directory> resolveBackupDirectory(
    LocalDbService db, {
    String customFolderPath = '',
    Directory? overrideDirectory,
  }) async {
    if (overrideDirectory != null) {
      await overrideDirectory.create(recursive: true);
      return overrideDirectory;
    }
    final cleanCustom = customFolderPath.trim();
    if (cleanCustom.isNotEmpty) {
      final dir = Directory(cleanCustom);
      await dir.create(recursive: true);
      return dir;
    }
    // In test or portable directory mode, keep backups inside the isolated db dir.
    if (db.hasExplicitDirectory && db.resolvedDirectory != null) {
      final dir = Directory(p.join(db.resolvedDirectory!.path, 'backups'));
      await dir.create(recursive: true);
      return dir;
    }
    if (!kIsWeb) {
      try {
        final docs = await getApplicationDocumentsDirectory();
        final dir = Directory(p.join(docs.path, 'StarGlobalCeramic_Backups'));
        await dir.create(recursive: true);
        return dir;
      } catch (_) {}
    }
    final fallbackBase =
        db.resolvedDirectory ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(fallbackBase.path, 'backups'));
    await dir.create(recursive: true);
    return dir;
  }

  static Future<BackupExportResult> exportBackup({
    required LocalDbService db,
    required Map<String, List<Map<String, dynamic>>> snapshot,
    bool automatic = false,
    Directory? overrideDirectory,
    DateTime? now,
    int? changeRevision,
  }) async {
    final config = await loadConfig(db);
    final dir = await resolveBackupDirectory(
      db,
      customFolderPath: config.customFolderPath,
      overrideDirectory: overrideDirectory,
    );
    final ts = (now ?? DateTime.now()).toLocal();
    final datePart = todayKey(ts);
    final timePart =
        '${ts.hour.toString().padLeft(2, '0')}${ts.minute.toString().padLeft(2, '0')}${ts.second.toString().padLeft(2, '0')}';
    final fileName = automatic
        ? 'StarGlobalERP_AutoBackup_$datePart.json'
        : 'StarGlobalERP_Backup_${datePart}_$timePart.json';
    final targetFile = File(p.join(dir.path, fileName));
    final tmpFile = File('${targetFile.path}.tmp');

    final totalRecords = snapshot.values.fold<int>(
      0,
      (sum, list) => sum + list.length,
    );

    final envelope = <String, dynamic>{
      'backupVersion': 1,
      'exportedAt': ts.toIso8601String(),
      'automatic': automatic,
      'shopSyncId': StationPrinterConfig.shopSyncId,
      'platform': StationPrinterConfig.currentPlatformLabel,
      'letterhead': InvoiceLetterheadConfig.toLetterheadMap(),
      'totalRecords': totalRecords,
      'collections': snapshot,
    };

    final encoded = const JsonEncoder.withIndent('  ').convert(envelope);
    await tmpFile.writeAsString(encoded, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tmpFile.rename(targetFile.path);

    await _pruneOldBackups(dir, keep: config.retentionCount);

    final updated = config.copyWith(
      lastBackupDate: datePart,
      lastBackupAtIso: ts.toIso8601String(),
      lastBackupFilePath: targetFile.path,
      lastBackupRevision: changeRevision ?? config.lastBackupRevision,
    );
    await saveConfig(db, updated);

    return BackupExportResult(
      file: targetFile,
      createdAt: ts,
      totalRecords: totalRecords,
    );
  }

  static Future<BackupExportResult?> runDailyBackupIfDue({
    required LocalDbService db,
    required Map<String, List<Map<String, dynamic>>> Function() snapshotBuilder,
    Directory? overrideDirectory,
    DateTime? now,
    int? changeRevision,
  }) async {
    if (kIsWeb || !db.isAvailable) return null;
    final config = await loadConfig(db);
    if (!config.autoDailyBackup) return null;
    final today = todayKey(now);
    final fileExists =
        config.lastBackupFilePath != null &&
        await File(config.lastBackupFilePath!).exists();
    final sameRevision =
        changeRevision == null || config.lastBackupRevision == changeRevision;
    if (config.lastBackupDate == today && fileExists && sameRevision) {
      return null;
    }
    return exportBackup(
      db: db,
      snapshot: snapshotBuilder(),
      automatic: true,
      overrideDirectory: overrideDirectory,
      now: now,
      changeRevision: changeRevision,
    );
  }

  static Future<void> _pruneOldBackups(Directory dir, {int keep = 14}) async {
    try {
      final entities = await dir.list().toList();
      final files =
          entities
              .whereType<File>()
              .where(
                (f) =>
                    p.basename(f.path).startsWith('StarGlobalERP_') &&
                    p.basename(f.path).endsWith('.json'),
              )
              .toList()
            ..sort(
              (a, b) =>
                  b.statSync().modified.compareTo(a.statSync().modified),
            );
      if (files.length > keep) {
        for (final extra in files.sublist(keep)) {
          await extra.delete();
        }
      }
    } catch (_) {}
  }
}
