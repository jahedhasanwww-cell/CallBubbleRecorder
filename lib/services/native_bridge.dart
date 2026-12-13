import 'package:flutter/services.dart';

class RecordingItem {
  final String path;
  final String name;
  final String fileName;
  final String appSource;
  final int timestamp;
  final int durationMs;
  final int sizeBytes;

  RecordingItem({
    required this.path,
    required this.name,
    required this.fileName,
    required this.appSource,
    required this.timestamp,
    required this.durationMs,
    required this.sizeBytes,
  });

  factory RecordingItem.fromMap(Map<dynamic, dynamic> map) {
    return RecordingItem(
      path: (map['path'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      fileName: (map['fileName'] ?? '').toString(),
      appSource: (map['appSource'] ?? 'Call').toString(),
      timestamp: (map['timestamp'] as num?)?.toInt() ?? 0,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

class NativeBridge {
  static const MethodChannel _channel =
      MethodChannel('com.tjkamrul.call_bubble_recorder/native');

  static Future<Map<String, bool>> getPermissionsStatus() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getPermissionsStatus');
    final out = <String, bool>{};
    res?.forEach((k, v) {
      out[k.toString()] = v == true;
    });
    return out;
  }

  static Future<void> requestBasicPermissions() async {
    await _channel.invokeMethod('requestBasicPermissions');
  }

  static Future<void> openOverlaySettings() async {
    await _channel.invokeMethod('openOverlaySettings');
  }

  static Future<void> openAccessibilitySettings() async {
    await _channel.invokeMethod('openAccessibilitySettings');
  }

  static Future<void> openBatterySettings() async {
    await _channel.invokeMethod('openBatterySettings');
  }

  static Future<void> openInstallUnknownAppsSettings() async {
    await _channel.invokeMethod('openInstallUnknownAppsSettings');
  }

  static Future<bool> showTestBubble() async {
    return (await _channel.invokeMethod<bool>('showTestBubble')) ?? false;
  }

  static Future<void> hideBubble() async {
    await _channel.invokeMethod('hideBubble');
  }

  static Future<Map<String, dynamic>> getSettings() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getSettings');
    final out = <String, dynamic>{};
    res?.forEach((k, v) {
      out[k.toString()] = v;
    });
    return out;
  }

  static Future<void> saveSettings(Map<String, dynamic> values) async {
    await _channel.invokeMethod('saveSettings', values);
  }

  static Future<List<RecordingItem>> getRecordings() async {
    final res = await _channel.invokeMethod<List<dynamic>>('getRecordings');
    if (res == null) return [];
    return res
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => RecordingItem.fromMap(e))
        .toList();
  }

  static Future<bool> deleteRecording(String path) async {
    return (await _channel.invokeMethod<bool>('deleteRecording', {'path': path})) ?? false;
  }

  static Future<bool> renameRecording(String path, String newName) async {
    return (await _channel.invokeMethod<bool>('renameRecording', {
          'path': path,
          'newName': newName,
        })) ??
        false;
  }

  static Future<bool> shareRecording(String path) async {
    return (await _channel.invokeMethod<bool>('shareRecording', {'path': path})) ?? false;
  }

  static Future<String> exportRecording(String path) async {
    return (await _channel.invokeMethod<String>('exportRecording', {'path': path})) ?? 'ERROR';
  }

  static Future<bool> playAudio(String path) async {
    return (await _channel.invokeMethod<bool>('playAudio', {'path': path})) ?? false;
  }

  static Future<void> pauseAudio() async {
    await _channel.invokeMethod('pauseAudio');
  }

  static Future<void> resumeAudio() async {
    await _channel.invokeMethod('resumeAudio');
  }

  static Future<void> seekAudio(int ms) async {
    await _channel.invokeMethod('seekAudio', {'ms': ms});
  }

  static Future<void> stopAudio() async {
    await _channel.invokeMethod('stopAudio');
  }

  static Future<Map<String, dynamic>> getPlaybackState() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getPlaybackState');
    final out = <String, dynamic>{};
    res?.forEach((k, v) {
      out[k.toString()] = v;
    });
    return out;
  }

  static Future<Map<String, dynamic>> getAppVersion() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getAppVersion');
    return {
      'versionName': (res?['versionName'] ?? '1.0.5').toString(),
      'versionCode': (res?['versionCode'] as num?)?.toInt() ?? 5,
    };
  }

  static Future<String> getUpdateDownloadDir() async {
    return (await _channel.invokeMethod<String>('getUpdateDownloadDir')) ?? '';
  }

  static Future<String> installApk(String path) async {
    return (await _channel.invokeMethod<String>('installApk', {'path': path})) ?? 'ERROR';
  }
}
