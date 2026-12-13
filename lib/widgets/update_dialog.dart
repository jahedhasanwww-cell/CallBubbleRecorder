import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../services/update_service.dart';

class UpdateDialog extends StatefulWidget {
  final UpdateInfo info;
  final VoidCallback? onBeforeInstall;

  const UpdateDialog({super.key, required this.info, this.onBeforeInstall});

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _downloading = false;
  double _progress = 0.0;
  int _received = 0;
  int _total = 0;
  String? _statusMessage;
  String? _downloadedPath;

  String _formatMb(int bytes) {
    if (bytes <= 0) return '0.0 MB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _startDownloadAndInstall() async {
    setState(() {
      _downloading = true;
      _progress = 0.0;
      _statusMessage = 'আপডেট ডাউনলোড হচ্ছে...';
    });

    try {
      final path = await UpdateService.downloadApk(
        widget.info,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            _total = total;
            _progress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _downloadedPath = path;
        _downloading = false;
        _statusMessage = 'ইনস্টলার ওপেন হচ্ছে...';
      });

      await _triggerInstall(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _statusMessage = 'ত্রুটি: $e';
      });
    }
  }

  Future<void> _triggerInstall(String path) async {
    widget.onBeforeInstall?.call();
    final result = await NativeBridge.installApk(path);
    if (!mounted) return;
    if (result == 'NEEDS_INSTALL_PERMISSION') {
      setState(() {
        _statusMessage =
            'সেটিংস থেকে "Install unknown apps" চালু করে ফিরে এসে আবার "ইনস্টল করুন" বাটনে চাপুন।';
      });
    } else if (result == 'STARTED') {
      setState(() {
        _statusMessage = 'অ্যান্ড্রয়েড ইনস্টলার চালু হয়েছে ✓';
      });
    } else {
      setState(() {
        _statusMessage = 'ইনস্টল শুরু করা যায়নি ($result)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pct = (_progress * 100).toStringAsFixed(0);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.system_update_rounded, color: cs.primary),
          const SizedBox(width: 10),
          const Expanded(child: Text('নতুন আপডেট পাওয়া গেছে!')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cs.primary.withAlpha(28),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('v${widget.info.currentVersion} → v${widget.info.latestVersion}',
                      style: TextStyle(fontWeight: FontWeight.bold, color: cs.primary)),
                  Text(_formatMb(widget.info.sizeBytes),
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text('নতুন যা আছে:', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(widget.info.releaseNotes, style: const TextStyle(fontSize: 13)),
            if (_downloading) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress > 0 ? _progress : null),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${_formatMb(_received)} / ${_formatMb(_total)}',
                      style: const TextStyle(fontSize: 12)),
                  Text('$pct%', style: const TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _statusMessage!,
                style: TextStyle(fontSize: 12.5, color: cs.secondary),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (!_downloading)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('পরে'),
          ),
        if (!_downloading && _downloadedPath != null)
          FilledButton.icon(
            onPressed: () => _triggerInstall(_downloadedPath!),
            icon: const Icon(Icons.install_mobile_rounded),
            label: const Text('ইনস্টল করুন'),
          )
        else if (!_downloading)
          FilledButton.icon(
            onPressed: _startDownloadAndInstall,
            icon: const Icon(Icons.download_rounded),
            label: const Text('আপডেট করুন'),
          ),
      ],
    );
  }
}
