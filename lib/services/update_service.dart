import 'dart:convert';
import 'dart:io';
import '../config/app_config.dart';
import 'native_bridge.dart';

class UpdateInfo {
  final String latestVersion;
  final String currentVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String fileName;
  final int sizeBytes;
  final bool hasUpdate;

  UpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.fileName,
    required this.sizeBytes,
    required this.hasUpdate,
  });
}

class UpdateService {
  static Future<UpdateInfo> checkForUpdate() async {
    final local = await NativeBridge.getAppVersion();
    final currentVersion = local['versionName'] as String;

    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse(AppConfig.latestReleaseApiUrl);
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 8));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'DeviceCare-Updater');

      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        throw Exception('GitHub Release পাওয়া যায়নি (HTTP ${res.statusCode})');
      }

      final body = await res.transform(utf8.decoder).join();
      final jsonMap = jsonDecode(body) as Map<String, dynamic>;

      final tagName = (jsonMap['tag_name'] ?? '').toString().trim();
      final latestClean = _normalizeVersion(tagName);
      final currentClean = _normalizeVersion(currentVersion);
      final notes = (jsonMap['body'] ?? 'নতুন আপডেট পাওয়া গেছে।').toString().trim();

      final assets = (jsonMap['assets'] as List<dynamic>? ?? []);
      String apkUrl = '';
      String apkName = 'update.apk';
      int apkSize = 0;

      for (final asset in assets) {
        if (asset is Map<String, dynamic>) {
          final name = (asset['name'] ?? '').toString();
          if (name.toLowerCase().endsWith('.apk')) {
            apkUrl = (asset['browser_download_url'] ?? '').toString();
            apkName = name;
            apkSize = (asset['size'] as num?)?.toInt() ?? 0;
            break;
          }
        }
      }

      final isNewer = apkUrl.isNotEmpty && _isVersionNewer(latestClean, currentClean);

      return UpdateInfo(
        latestVersion: latestClean.isEmpty ? tagName : latestClean,
        currentVersion: currentClean,
        releaseNotes: notes.isEmpty ? 'বাগ ফিক্স এবং পারফরম্যান্স উন্নতি।' : notes,
        downloadUrl: apkUrl,
        fileName: apkName,
        sizeBytes: apkSize,
        hasUpdate: isNewer,
      );
    } on SocketException {
      throw Exception('ইন্টারনেট সংযোগ নেই (অফলাইন মোডে সব রেকর্ডিং শোনা ও শেয়ার করা যাবে)');
    } finally {
      client.close();
    }
  }

  static Future<String> downloadApk(
    UpdateInfo info, {
    required void Function(int received, int total) onProgress,
  }) async {
    final cacheDir = await NativeBridge.getUpdateDownloadDir();
    final targetPath = '$cacheDir/${info.fileName}';
    final outFile = File(targetPath);
    if (await outFile.exists()) {
      await outFile.delete();
    }

    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 25);
    try {
      final req = await client.getUrl(Uri.parse(info.downloadUrl));
      req.headers.set('User-Agent', 'DeviceCare-Updater');
      final res = await req.close();

      if (res.statusCode != 200) {
        throw Exception('ডাউনলোড ব্যর্থ হয়েছে (HTTP ${res.statusCode})');
      }

      final total = res.contentLength > 0 ? res.contentLength : info.sizeBytes;
      int received = 0;
      final sink = outFile.openWrite();

      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }

      await sink.flush();
      await sink.close();
      return targetPath;
    } finally {
      client.close();
    }
  }

  static String _normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.toLowerCase().startsWith('v')) {
      v = v.substring(1);
    }
    if (v.contains('+')) {
      v = v.split('+').first;
    }
    if (v.contains('-')) {
      v = v.split('-').first;
    }
    return v.trim();
  }

  static bool _isVersionNewer(String latest, String current) {
    final lParts = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final cParts = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final maxLen = lParts.length > cParts.length ? lParts.length : cParts.length;
    for (int i = 0; i < maxLen; i++) {
      final l = i < lParts.length ? lParts[i] : 0;
      final c = i < cParts.length ? cParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }
}
