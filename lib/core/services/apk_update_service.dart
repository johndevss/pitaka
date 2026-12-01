import 'dart:developer';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApkUpdateService {
  final Dio _dio;

  ApkUpdateService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(minutes: 2),
            ),
          );

  /// Downloads, verifies, and hands the APK to Android's user-confirmed installer.
  Future<void> downloadAndInstall({
    required String downloadUrl,
    required String version,
    required String expectedSha256,
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.tryParse(downloadUrl);
    if (uri == null || uri.scheme != 'https' || uri.host != 'github.com') {
      throw const FormatException('The update download URL is not trusted.');
    }

    final directory = await getApplicationSupportDirectory();
    final updatesDirectory = Directory(p.join(directory.path, 'updates'));
    await updatesDirectory.create(recursive: true);
    final safeVersion = version.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final apkFile = File(
      p.join(updatesDirectory.path, 'update-$safeVersion.apk'),
    );

    try {
      if (await apkFile.exists()) await apkFile.delete();

      var lastReportedPercent = -1;
      await _dio.download(
        downloadUrl,
        apkFile.path,
        cancelToken: cancelToken,
        options: Options(persistentConnection: false),
        onReceiveProgress: (received, total) {
          if (total <= 0) return;
          final percent = ((received / total) * 100).floor();
          if (percent != lastReportedPercent) {
            lastReportedPercent = percent;
            onProgress(received / total);
          }
        },
      );

      if (!await apkFile.exists() || await apkFile.length() == 0) {
        throw const FormatException('The downloaded APK is empty.');
      }
      onProgress(1.0);
      await _verifyDigest(apkFile, expectedSha256);

      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_pendingVersionKey, version);
      final result = await OpenFilex.open(apkFile.path);
      if (result.type != ResultType.done) {
        await preferences.remove(_pendingVersionKey);
        throw StateError(
          'Android could not open the installer: ${result.message}',
        );
      }
    } catch (error) {
      if (await apkFile.exists()) {
        try {
          await apkFile.delete();
        } catch (_) {}
      }
      if (error is DioException && CancelToken.isCancel(error)) {
        log('APK download was cancelled by the user.');
        return;
      }
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(_pendingVersionKey);
      log('APK download/install handoff failed: $error');
      rethrow;
    }
  }

  Future<void> _verifyDigest(File apkFile, String expectedDigest) async {
    final expected = expectedDigest.startsWith('sha256:')
        ? expectedDigest.substring('sha256:'.length)
        : expectedDigest;
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(expected)) {
      throw const FormatException(
        'GitHub did not provide a valid APK checksum.',
      );
    }

    final actual = await sha256.bind(apkFile.openRead()).first;
    if (actual.toString().toLowerCase() != expected.toLowerCase()) {
      throw const FormatException(
        'The downloaded APK did not match GitHub’s published checksum.',
      );
    }
  }

  static const String _pendingVersionKey = 'pending_update_version';

  static Future<String?> takePendingVersion() async {
    final preferences = await SharedPreferences.getInstance();
    final version = preferences.getString(_pendingVersionKey);
    if (version != null) await preferences.remove(_pendingVersionKey);
    return version;
  }
}
