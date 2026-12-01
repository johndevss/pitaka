import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

import 'package:pitaka/core/database/database_helper.dart';

/// Encrypted, versioned backup flow for safely moving local data between installs.
class EncryptedBackupService {
  static const int _kdfIterations = 250000;
  static const int _maxBackupBytes = 256 * 1024 * 1024;
  static const List<int> _magic = [80, 73, 84, 65, 75, 65, 49, 10]; // PITAKA1\n
  static final AesGcm _cipher = AesGcm.with256bits();
  static final Pbkdf2 _kdf = Pbkdf2.hmacSha256(
    iterations: _kdfIterations,
    bits: 256,
  );

  Future<File> createEncryptedBackup(String passphrase) async {
    _validatePassphrase(passphrase);
    final directory = await getTemporaryDirectory();
    final backupDirectory = Directory(p.join(directory.path, 'pitaka_backups'));
    await backupDirectory.create(recursive: true);
    await _removeExpiredBackups(backupDirectory);

    final timestamp = DateTime.now().toUtc().millisecondsSinceEpoch;
    final snapshot = File(
      p.join(directory.path, 'pitaka-snapshot-$timestamp.db'),
    );
    final output = File(
      p.join(backupDirectory.path, 'pitaka-backup-$timestamp.pitaka'),
    );

    try {
      final db = await DatabaseHelper.initDb();
      final escapedPath = snapshot.path.replaceAll("'", "''");
      await db.execute("VACUUM INTO '$escapedPath'");
      final databaseBytes = await snapshot.readAsBytes();
      if (databaseBytes.length > _maxBackupBytes) {
        throw StateError('The database is too large to export safely.');
      }

      final encrypted = await encryptPayload(databaseBytes, passphrase);
      await output.writeAsBytes(encrypted, flush: true);
      return output;
    } finally {
      if (await snapshot.exists()) await snapshot.delete();
    }
  }

  Future<void> shareEncryptedBackup(String passphrase) async {
    final backup = await createEncryptedBackup(passphrase);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(backup.path, mimeType: 'application/octet-stream')],
        subject: 'Pitaka encrypted backup',
        title: 'Save your Pitaka backup',
      ),
    );
  }

  Future<bool> restoreFromPicker(String passphrase) async {
    _validatePassphrase(passphrase);
    final selectedFile = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Pitaka encrypted backup', extensions: ['pitaka']),
      ],
    );
    if (selectedFile == null) return false;

    final encryptedBytes = await selectedFile.readAsBytes();
    final databaseBytes = await decryptPayload(encryptedBytes, passphrase);
    final temporaryDirectory = await getTemporaryDirectory();
    final timestamp = DateTime.now().toUtc().millisecondsSinceEpoch;
    final snapshot = File(
      p.join(temporaryDirectory.path, 'pitaka-restore-$timestamp.db'),
    );

    try {
      await snapshot.writeAsBytes(databaseBytes, flush: true);
      await _validateDatabase(snapshot);
      await DatabaseHelper.replaceDatabaseFromFile(snapshot);
      return true;
    } finally {
      if (await snapshot.exists()) await snapshot.delete();
    }
  }

  @visibleForTesting
  static Future<Uint8List> encryptPayload(
    List<int> payload,
    String passphrase,
  ) async {
    _validatePassphrase(passphrase);
    if (payload.length > _maxBackupBytes) {
      throw ArgumentError('Backup payload exceeds the supported size.');
    }

    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final secretKey = await _kdf.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final secretBox = await _cipher.encrypt(payload, secretKey: secretKey);
    return Uint8List.fromList([
      ..._magic,
      ...salt,
      ...secretBox.concatenation(),
    ]);
  }

  @visibleForTesting
  static Future<Uint8List> decryptPayload(
    List<int> encrypted,
    String passphrase,
  ) async {
    _validatePassphrase(passphrase);
    const headerLength = 8 + 16;
    final minimumLength =
        headerLength + _cipher.nonceLength + _cipher.macAlgorithm.macLength;
    if (encrypted.length < minimumLength ||
        encrypted.length > _maxBackupBytes + minimumLength) {
      throw const FormatException('This backup file is invalid or too large.');
    }

    for (var index = 0; index < _magic.length; index++) {
      if (encrypted[index] != _magic[index]) {
        throw const FormatException('This is not a Pitaka backup file.');
      }
    }

    final salt = encrypted.sublist(8, headerLength);
    final secretKey = await _kdf.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final secretBox = SecretBox.fromConcatenation(
      encrypted.sublist(headerLength),
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    );

    try {
      return Uint8List.fromList(
        await _cipher.decrypt(secretBox, secretKey: secretKey),
      );
    } on SecretBoxAuthenticationError {
      throw const FormatException(
        'The passphrase is incorrect or the backup file is damaged.',
      );
    }
  }

  static void _validatePassphrase(String passphrase) {
    if (passphrase.trim().length < 12) {
      throw ArgumentError('Use a backup passphrase of at least 12 characters.');
    }
  }

  Future<void> _validateDatabase(File databaseFile) async {
    final db = await sqflite.openDatabase(databaseFile.path, readOnly: true);
    try {
      final integrityRows = await db.rawQuery('PRAGMA integrity_check');
      if (integrityRows.isEmpty || integrityRows.first.values.first != 'ok') {
        throw const FormatException(
          'The backup database failed integrity validation.',
        );
      }

      final versionRows = await db.rawQuery('PRAGMA user_version');
      final version = (versionRows.first.values.first as num?)?.toInt() ?? 0;
      if (version < 1 || version > DatabaseHelper.schemaVersion) {
        throw FormatException(
          'Backup database version $version is not supported by this app.',
        );
      }

      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final tableNames = tables.map((row) => row['name']).toSet();
      const requiredTables = {'accounts', 'categories', 'transactions'};
      if (!tableNames.containsAll(requiredTables)) {
        throw const FormatException(
          'The backup is missing required Pitaka data.',
        );
      }
    } finally {
      await db.close();
    }
  }

  Future<void> _removeExpiredBackups(Directory directory) async {
    final cutoff = DateTime.now().subtract(const Duration(days: 14));
    await for (final entity in directory.list()) {
      if (entity is File && entity.path.endsWith('.pitaka')) {
        final modified = await entity.lastModified();
        if (modified.isBefore(cutoff)) await entity.delete();
      }
    }
  }
}
