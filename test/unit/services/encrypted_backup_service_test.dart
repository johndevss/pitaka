import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pitaka/core/services/encrypted_backup_service.dart';

void main() {
  group('EncryptedBackupService payload encryption', () {
    const passphrase = 'Correct Horse Battery Staple 42';
    final payload = utf8.encode('private finance database sample');

    test('encrypts and decrypts a payload with the same passphrase', () async {
      final encrypted = await EncryptedBackupService.encryptPayload(
        payload,
        passphrase,
      );

      expect(base64Encode(encrypted), isNot(contains('private finance')));
      expect(
        await EncryptedBackupService.decryptPayload(encrypted, passphrase),
        payload,
      );
    });

    test('rejects a wrong passphrase', () async {
      final encrypted = await EncryptedBackupService.encryptPayload(
        payload,
        passphrase,
      );

      await expectLater(
        EncryptedBackupService.decryptPayload(
          encrypted,
          'another incorrect passphrase',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a modified backup', () async {
      final encrypted = await EncryptedBackupService.encryptPayload(
        payload,
        passphrase,
      );
      encrypted[encrypted.length - 1] ^= 0x01;

      await expectLater(
        EncryptedBackupService.decryptPayload(encrypted, passphrase),
        throwsA(isA<FormatException>()),
      );
    });

    test('requires a strong passphrase', () async {
      await expectLater(
        EncryptedBackupService.encryptPayload(payload, 'short'),
        throwsArgumentError,
      );
    });
  });
}
