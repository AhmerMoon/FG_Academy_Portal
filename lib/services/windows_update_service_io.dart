import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class WindowsUpdateInfo {
  final int buildNumber;
  final Uri setupUrl;
  final String digest;
  final int size;

  const WindowsUpdateInfo(
    this.buildNumber,
    this.setupUrl,
    this.digest,
    this.size,
  );
}

class WindowsUpdateService {
  static const _repository = String.fromEnvironment('GITHUB_REPOSITORY');
  static const _setupAsset = 'Academy_Portal_Setup.exe';

  static bool get supported => Platform.isWindows;

  Future<WindowsUpdateInfo?> check() async {
    if (!supported ||
        !RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(_repository)) {
      return null;
    }
    final installed =
        int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    final client = http.Client();
    try {
      final response = await client
          .get(
            Uri.https('api.github.com', '/repos/$_repository/releases/latest'),
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'FG-Academy-Portal',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw StateError(
          'Could not check GitHub releases (${response.statusCode}).',
        );
      }
      final release = jsonDecode(response.body) as Map<String, dynamic>;
      final tag = release['tag_name']?.toString() ?? '';
      final match = RegExp(r'^android-(\d+)$').firstMatch(tag);
      if (match == null) {
        throw StateError('Latest release has an unknown version.');
      }
      final latest = int.parse(match.group(1)!);
      if (latest <= installed) return null;
      final assets = release['assets'] as List? ?? const [];
      for (final asset in assets) {
        if (asset is! Map || asset['name'] != _setupAsset) continue;
        final url = Uri.tryParse(
          asset['browser_download_url']?.toString() ?? '',
        );
        final digest = asset['digest']?.toString() ?? '';
        final size = (asset['size'] as num?)?.toInt() ?? 0;
        if (url == null ||
            url.scheme != 'https' ||
            url.host != 'github.com' ||
            !RegExp(r'^sha256:[a-fA-F0-9]{64}$').hasMatch(digest) ||
            size <= 0 ||
            size > 500 * 1024 * 1024) {
          throw StateError(
            'The release installer is not ready yet. Try again later.',
          );
        }
        return WindowsUpdateInfo(
          latest,
          url,
          digest.substring(7).toLowerCase(),
          size,
        );
      }
      throw StateError(
        'The Windows installer is not in the latest release yet.',
      );
    } finally {
      client.close();
    }
  }

  Future<void> install(
    WindowsUpdateInfo update,
    void Function(double) onProgress,
  ) async {
    final client = http.Client();
    final folder = await Directory.systemTemp.createTemp(
      'academy-portal-update-',
    );
    final installer = File(
      '${folder.path}${Platform.pathSeparator}$_setupAsset',
    );
    try {
      final response = await client
          .send(http.Request('GET', update.setupUrl))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw StateError('Installer download failed (${response.statusCode}).');
      }
      var received = 0;
      final output = installer.openWrite();
      try {
        await for (final chunk in response.stream) {
          received += chunk.length;
          if (received > update.size) {
            throw StateError('Downloaded installer is larger than expected.');
          }
          output.add(chunk);
          onProgress(received / update.size);
        }
      } finally {
        await output.close();
      }
      if (received != update.size) {
        throw StateError('Installer download is incomplete.');
      }
      final actual = (await sha256.bind(installer.openRead()).first).toString();
      if (actual != update.digest) {
        throw StateError('Installer verification failed.');
      }
      await Process.start(installer.path, [
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
      ], mode: ProcessStartMode.detached);
      exit(0);
    } catch (_) {
      if (await installer.exists()) await installer.delete();
      rethrow;
    } finally {
      client.close();
    }
  }
}
