import 'dart:async';
import 'package:flutter/material.dart';
import 'screens/settings_subpages.dart';
import 'services/native_bridge.dart';
import 'services/update_service.dart';
import 'widgets/lock_screen.dart';
import 'widgets/update_dialog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DeviceCareApp());
}

class DeviceCareApp extends StatefulWidget {
  const DeviceCareApp({super.key});

  @override
  State<DeviceCareApp> createState() => _DeviceCareAppState();
}

class _DeviceCareAppState extends State<DeviceCareApp> {
  bool _darkMode = true;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    try {
      final s = await NativeBridge.getSettings();
      if (mounted) {
        setState(() {
          _darkMode = s['dark_mode'] != false;
        });
      }
    } catch (_) {}
  }

  void _toggleTheme(bool dark) {
    setState(() => _darkMode = dark);
    NativeBridge.saveSettings({'dark_mode': dark});
  }

  @override
  Widget build(BuildContext context) {
    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF10B981),
      brightness: Brightness.dark,
      surface: const Color(0xFF0F172A),
    );
    final lightScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0D9488),
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: 'Device Care',
      debugShowCheckedModeBanner: false,
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: darkScheme,
        scaffoldBackgroundColor: const Color(0xFF0B1120),
        cardColor: const Color(0xFF162032),
      ),
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: lightScheme,
      ),
      home: HomeShell(
        darkMode: _darkMode,
        onThemeChanged: _toggleTheme,
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final bool darkMode;
  final ValueChanged<bool> onThemeChanged;

  const HomeShell({
    super.key,
    required this.darkMode,
    required this.onThemeChanged,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tabIndex = 0;

  Map<String, bool> _perms = {};
  Map<String, dynamic> _settings = {};
  List<RecordingItem> _recordings = [];
  FolderInfo _folderInfo = FolderInfo(
    folderName: 'Device Care',
    localPath: '',
    displayPath: 'Internal Storage / Device Care',
    isPermanent: false,
    noMediaProtected: true,
  );
  String _selectedFilter = 'All';
  String _searchQuery = '';
  bool _loading = true;

  // Lock state
  bool _isLocked = false;
  bool _initialLockChecked = false;
  bool _suppressNextAutoLock = false;
  bool _deviceBiometricAvailable = false;

  String _versionName = '1.0.8';
  int _versionCode = 8;
  bool _checkingUpdate = false;
  bool _autoCheckedOnce = false;
  bool _autoSyncedTgOnce = false;

  // Offline Built-in Audio Player state
  String? _playingPath;
  bool _isPlaying = false;
  int _positionMs = 0;
  int _durationMs = 0;
  Timer? _playerTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshAll();
    _playerTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (_playingPath != null && !_isLocked) {
        _syncPlaybackState();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playerTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (_suppressNextAutoLock) {
        return;
      }
      if (_settings['app_lock_enabled'] == true && _settings['lock_on_exit'] != false) {
        if (mounted && !_isLocked) {
          setState(() => _isLocked = true);
        }
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_suppressNextAutoLock) {
        _suppressNextAutoLock = false;
      }
      _refreshAll(silent: true);
    }
  }

  Future<void> _launchExternalAction(Future<dynamic> Function() action) async {
    _suppressNextAutoLock = true;
    try {
      await action();
    } catch (_) {
      _suppressNextAutoLock = false;
    }
  }

  Future<void> _refreshAll({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => _loading = true);
    }
    try {
      final perms = await NativeBridge.getPermissionsStatus();
      final settings = await NativeBridge.getSettings();
      final recs = await NativeBridge.getRecordings();
      final ver = await NativeBridge.getAppVersion();
      final folder = await NativeBridge.getFolderInfo();
      final bioAvail = await NativeBridge.canAuthenticateBiometric();

      if (!mounted) return;
      final shouldLockInitially = !_initialLockChecked && settings['app_lock_enabled'] == true;
      _initialLockChecked = true;

      setState(() {
        _perms = perms;
        _settings = settings;
        _recordings = recs;
        _folderInfo = folder;
        _deviceBiometricAvailable = bioAvail;
        _versionName = ver['versionName'] as String;
        _versionCode = ver['versionCode'] as int;
        if (shouldLockInitially) {
          _isLocked = true;
        }
        _loading = false;
      });

      if (!_isLocked) {
        _runBackgroundTasks(settings);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _runBackgroundTasks(Map<String, dynamic> settings) {
    if (!_autoCheckedOnce && (settings['auto_check_update'] != false)) {
      _autoCheckedOnce = true;
      unawaited(_checkForUpdate(manual: false));
    }
    if (!_autoSyncedTgOnce && settings['tg_backup_enabled'] == true) {
      _autoSyncedTgOnce = true;
      unawaited(NativeBridge.syncTelegramBackup(manual: false).then((res) {
        final uploaded = (res['uploaded'] as int?) ?? 0;
        if (uploaded > 0 && mounted) {
          _refreshAll(silent: true);
        }
      }));
    }
  }

  bool get _isCoreSetupComplete =>
      (_perms['mic'] == true) &&
      (_perms['overlay'] == true) &&
      (_perms['accessibility'] == true) &&
      (_perms['permanentStorage'] == true);

  bool get _isMasterOn => _settings['enable_service'] != false;

  int get _pendingTelegramCount => _recordings.where((r) => !r.isBackedUp).length;

  Future<void> _syncPlaybackState() async {
    try {
      final st = await NativeBridge.getPlaybackState();
      if (!mounted) return;
      setState(() {
        _playingPath = st['currentPath'] as String?;
        _isPlaying = st['isPlaying'] == true;
        _positionMs = (st['positionMs'] as num?)?.toInt() ?? 0;
        _durationMs = (st['durationMs'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {}
  }

  Future<void> _playRecording(RecordingItem item) async {
    if (_playingPath == item.path) {
      if (_isPlaying) {
        await NativeBridge.pauseAudio();
      } else {
        await NativeBridge.resumeAudio();
      }
      await _syncPlaybackState();
      return;
    }
    final ok = await NativeBridge.playAudio(item.path);
    if (ok) {
      setState(() => _playingPath = item.path);
      await _syncPlaybackState();
    } else {
      _showSnack('ফাইলটি প্লে করা যায়নি');
    }
  }

  Future<void> _shareRecording(RecordingItem item) async {
    bool ok = false;
    await _launchExternalAction(() async {
      ok = await NativeBridge.shareRecording(item.path);
    });
    if (!ok) {
      _showSnack('শেয়ার মেনু ওপেন করা যায়নি');
    }
  }

  Future<void> _uploadSingleToTelegram(RecordingItem item) async {
    _showSnack('Telegram চ্যানেলে আপলোড হচ্ছে...');
    final res = await NativeBridge.uploadSingleToTelegram(item.path);
    if (!mounted) return;
    _showSnack((res['message'] ?? '').toString());
    if (res['ok'] == true) {
      _refreshAll(silent: true);
    }
  }

  Future<void> _toggleMasterSwitch(bool enable) async {
    await _updateSetting('enable_service', enable);
    if (enable) {
      _showSnack('অটো কল ডিটেকশন চালু হয়েছে ✓');
    } else {
      _showSnack('সম্পূর্ণ বন্ধ করা হয়েছে — কল আসলেও ভাসমান আইকন উঠবে না');
    }
  }

  Future<void> _toggleAppLock(bool enable) async {
    if (!enable) {
      await _updateSetting('app_lock_enabled', false);
      _showSnack('অ্যাপ লক বন্ধ করা হয়েছে');
      return;
    }

    final hasPin = _settings['has_custom_pin'] == true;
    final canBio = await NativeBridge.canAuthenticateBiometric();

    if (!hasPin && !canBio) {
      _showSnack('আগে ৪ সংখ্যার একটি পিন সেট করুন');
      final setOk = await _showSetPinDialog();
      if (!setOk) return;
    }

    await _updateSetting('app_lock_enabled', true);
    if (canBio) {
      await _updateSetting('use_biometric', true);
    }
    _showSnack('অ্যাপ লক চালু হয়েছে ✓');
  }

  Future<bool> _showSetPinDialog() async {
    final pin1Ctrl = TextEditingController();
    final pin2Ctrl = TextEditingController();
    String? err;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('৪-ডিজিট পিন সেট করুন'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pin1Ctrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                decoration: const InputDecoration(
                  labelText: 'নতুন ৪ সংখ্যার পিন',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pin2Ctrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                decoration: const InputDecoration(
                  labelText: 'পিনটি আবার লিখুন',
                  border: OutlineInputBorder(),
                ),
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12.5)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
            FilledButton(
              onPressed: () {
                final p1 = pin1Ctrl.text.trim();
                final p2 = pin2Ctrl.text.trim();
                if (p1.length != 4 || int.tryParse(p1) == null) {
                  setDlgState(() => err = 'ঠিক ৪টি সংখ্যা (0-9) দিন');
                  return;
                }
                if (p1 != p2) {
                  setDlgState(() => err = 'দুইবার দেওয়া পিন মেলেনি');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('সেভ করুন'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await NativeBridge.setCustomPin(pin1Ctrl.text.trim());
      await _refreshAll(silent: true);
      _showSnack('৪-ডিজিট পিন সেভ হয়েছে ✓');
      return true;
    }
    return false;
  }

  Future<void> _openDeviceCareFolderSheet() async {
    await _refreshAll(silent: true);
    if (!mounted) return;

    int totalBytes = 0;
    for (final r in _recordings) {
      totalBytes += r.sizeBytes;
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withAlpha(35),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.folder_special_rounded,
                        color: Color(0xFF10B981),
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_folderInfo.folderName} ফোল্ডার',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_recordings.length}টি ফাইল • ${_formatSize(totalBytes)}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (_folderInfo.isPermanent
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B))
                        .withAlpha(24),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: (_folderInfo.isPermanent
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B))
                          .withAlpha(90),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _folderInfo.isPermanent
                                ? Icons.verified_rounded
                                : Icons.warning_amber_rounded,
                            color: _folderInfo.isPermanent
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _folderInfo.isPermanent
                                  ? 'স্থায়ী ফোল্ডার চালু আছে ✓'
                                  : 'স্থায়ী ফোল্ডার পারমিশন চালু নেই',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _folderInfo.isPermanent
                            ? 'লোকেশন: Internal Storage / Device Care\n• অ্যাপ আনইনস্টল বা Clear Data করলেও রেকর্ডিং মুছবে না।\n• ভেতরে .nomedia থাকায় কোনো মিউজিক প্লেয়ারে অটো বাজবে না।'
                            : 'নিচের বাটনে চাপ দিয়ে "All files access" চালু করলেই সব রেকর্ডিং সরাসরি Internal Storage / Device Care ফোল্ডারে সেভ হবে।',
                        style: const TextStyle(fontSize: 12.2, height: 1.45),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_folderInfo.isPermanent)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        String res = 'ERROR';
                        await _launchExternalAction(() async {
                          res = await NativeBridge.openDeviceCareFolderInFiles();
                        });
                        if (!mounted) return;
                        if (res == 'NO_FILE_MANAGER') {
                          _showSnack('ফোনের Files অ্যাপে Internal Storage -> Device Care ফোল্ডারে সব ফাইল পাবেন।');
                        }
                      },
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('Device Care ফোল্ডার ওপেন করুন'),
                    ),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _launchExternalAction(() => NativeBridge.openAllFilesAccessSettings());
                      },
                      icon: const Icon(Icons.sd_storage_rounded),
                      label: const Text('স্থায়ী স্টোরেজ (All Files Access) চালু করুন'),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _checkForUpdate({required bool manual}) async {
    if (_checkingUpdate) return;
    if (manual && mounted) {
      setState(() => _checkingUpdate = true);
    }
    try {
      final info = await UpdateService.checkForUpdate();
      if (!mounted) return;
      if (manual) setState(() => _checkingUpdate = false);

      if (info.hasUpdate) {
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => UpdateDialog(
            info: info,
            onBeforeInstall: () {
              _suppressNextAutoLock = true;
            },
          ),
        );
      } else if (manual) {
        _showSnack('আপনি সর্বশেষ ভার্সন (v${info.currentVersion}) ব্যবহার করছেন ✓');
      }
    } catch (e) {
      if (!mounted) return;
      if (manual) {
        setState(() => _checkingUpdate = false);
        _showSnack(e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _updateSetting(String key, dynamic value) async {
    setState(() => _settings[key] = value);
    await NativeBridge.saveSettings({key: value});
  }

  Future<void> _showRenameDialog(RecordingItem item) async {
    final controller = TextEditingController(text: item.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('নাম পরিবর্তন করুন'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'নতুন নাম লিখুন',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('বাতিল')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('সেভ করুন'),
          ),
        ],
      ),
    );
    if (newName != null && newName.isNotEmpty && newName != item.name) {
      final ok = await NativeBridge.renameRecording(item.path, newName);
      if (ok) {
        _showSnack('নাম পরিবর্তন হয়েছে ✓');
        _refreshAll(silent: true);
      } else {
        _showSnack('নাম পরিবর্তন করা যায়নি');
      }
    }
  }

  Future<void> _confirmDelete(RecordingItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ফাইল মুছে ফেলবেন?'),
        content: Text('"${item.name}" ফোন থেকে মুছে যাবে।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('মুছে ফেলুন'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await NativeBridge.deleteRecording(item.path);
      _showSnack('ডিলিট হয়েছে');
      _refreshAll(silent: true);
    }
  }

  String _formatDuration(int ms) {
    final totalSec = (ms / 1000).floor().clamp(0, 86400);
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _formatDate(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final min = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month}/${dt.year} • $h:$min $ampm';
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Color _badgeColor(String appSource) {
    switch (appSource) {
      case 'WhatsApp':
      case 'WA Business':
        return const Color(0xFF22C55E);
      case 'IMO':
        return const Color(0xFF3B82F6);
      case 'Telegram':
        return const Color(0xFF0EA5E9);
      case 'Messenger':
        return const Color(0xFFA855F7);
      case 'Phone Call':
        return const Color(0xFF14B8A6);
      default:
        return const Color(0xFFF59E0B);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLocked) {
      return LockScreenOverlay(
        hasCustomPin: _settings['has_custom_pin'] == true,
        useBiometric: _settings['use_biometric'] != false && _deviceBiometricAvailable,
        onUnlocked: () {
          setState(() => _isLocked = false);
          _runBackgroundTasks(_settings);
        },
      );
    }

    final pages = [
      _buildArchiveTab(),
      _buildSetupTab(),
      _buildSettingsHubTab(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.verified_user_rounded, color: Color(0xFF10B981), size: 22),
            SizedBox(width: 8),
            Text('Device Care', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          if (_settings['app_lock_enabled'] == true)
            IconButton(
              tooltip: 'এখনই লক করুন',
              icon: const Icon(Icons.lock_rounded),
              onPressed: () {
                NativeBridge.stopAudio();
                setState(() {
                  _playingPath = null;
                  _isLocked = true;
                });
              },
            ),
          IconButton(
            tooltip: 'Device Care ফোল্ডার',
            icon: const Icon(Icons.folder_special_rounded),
            onPressed: _openDeviceCareFolderSheet,
          ),
          IconButton(
            tooltip: 'আপডেট চেক করুন',
            icon: _checkingUpdate
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_rounded),
            onPressed: () => _checkForUpdate(manual: true),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(child: pages[_tabIndex]),
                if (_playingPath != null) _buildMiniPlayer(),
              ],
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) {
          setState(() => _tabIndex = i);
          _refreshAll(silent: true);
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.folder_copy_rounded),
            label: 'Device Care',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: !_isCoreSetupComplete,
              child: const Icon(Icons.shield_rounded),
            ),
            label: 'স্ট্যাটাস',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            label: 'সেটিংস',
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // TAB 1: Home Screen with Master Power Switch + Manual Bubble + Offline Archive
  // -------------------------------------------------------------------------
  Widget _buildArchiveTab() {
    final filtered = _recordings.where((r) {
      final matchesFilter = _selectedFilter == 'All' ||
          (_selectedFilter == 'WhatsApp' && (r.appSource == 'WhatsApp' || r.appSource == 'WA Business')) ||
          (_selectedFilter == 'IMO' && r.appSource == 'IMO') ||
          (_selectedFilter == 'Phone Call' && r.appSource == 'Phone Call') ||
          (_selectedFilter == 'Other' &&
              r.appSource != 'WhatsApp' &&
              r.appSource != 'WA Business' &&
              r.appSource != 'IMO' &&
              r.appSource != 'Phone Call');
      final matchesSearch = _searchQuery.isEmpty ||
          r.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          r.appSource.toLowerCase().contains(_searchQuery.toLowerCase());
      return matchesFilter && matchesSearch;
    }).toList();

    final masterOn = _isMasterOn;

    return RefreshIndicator(
      onRefresh: () => _refreshAll(silent: true),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Master Power Switch Hero Card
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: !masterOn
                    ? [const Color(0xFF1E293B), const Color(0xFF0F172A)]
                    : (_isCoreSetupComplete
                        ? [const Color(0xFF064E3B), const Color(0xFF0F172A)]
                        : [const Color(0xFF7C2D12), const Color(0xFF0F172A)]),
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: !masterOn
                    ? Colors.white24
                    : (_isCoreSetupComplete
                        ? const Color(0xFF10B981).withAlpha(130)
                        : const Color(0xFFF59E0B).withAlpha(140)),
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: !masterOn
                          ? Colors.blueGrey
                          : (_isCoreSetupComplete
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B)),
                      child: Icon(
                        !masterOn
                            ? Icons.power_off_rounded
                            : (_isCoreSetupComplete
                                ? Icons.shield_rounded
                                : Icons.warning_amber_rounded),
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            !masterOn
                                ? 'সার্ভিস সম্পূর্ণ বন্ধ আছে (OFF)'
                                : (_isCoreSetupComplete
                                    ? 'অটো সার্ভিস চালু আছে (ON) ✓'
                                    : 'পারমিশন সেটআপ বাকি আছে'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            !masterOn
                                ? 'কল আসলেও ভাসমান আইকন উঠবে না — চাইলে নিচ থেকে ম্যানুয়ালি আনুন'
                                : (_isCoreSetupComplete
                                    ? 'কল আসলেই ভাসমান আইকন উঠবে (WhatsApp, IMO, ফোন কল)'
                                    : 'সব পারমিশন চালু করতে "স্ট্যাটাস" ট্যাবে যান'),
                            style: TextStyle(color: Colors.white.withAlpha(195), fontSize: 11.8),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: masterOn,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: _toggleMasterSwitch,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          final ok = await NativeBridge.showTestBubble();
                          if (!ok) {
                            _showSnack('আগে "ভাসমান আইকন (Overlay)" পারমিশন চালু করুন');
                            setState(() => _tabIndex = 1);
                          } else {
                            _showSnack('ম্যানুয়াল ভাসমান বাটন চালু হয়েছে ✓');
                          }
                        },
                        icon: const Icon(Icons.layers_rounded, size: 18),
                        label: const Text('ম্যানুয়াল বাটন', style: TextStyle(fontSize: 12.5)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _openDeviceCareFolderSheet,
                        icon: const Icon(Icons.folder_special_rounded, size: 18),
                        label: const Text('ফোল্ডার ওপেন', style: TextStyle(fontSize: 12.5)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Search Box
          TextField(
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Device Care ফোল্ডারে খুঁজুন...',
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
            ),
          ),
          const SizedBox(height: 10),

          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in [
                  ('All', 'সব (${_recordings.length})'),
                  ('WhatsApp', 'WhatsApp'),
                  ('IMO', 'IMO'),
                  ('Phone Call', 'ফোন কল'),
                  ('Other', 'অন্যান্য'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      selected: _selectedFilter == item.$1,
                      label: Text(item.$2),
                      onSelected: (_) => setState(() => _selectedFilter = item.$1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 42),
              child: Column(
                children: [
                  Icon(Icons.folder_open_rounded,
                      size: 56, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 12),
                  const Text(
                    'Device Care ফোল্ডারে এখনো কোনো ফাইল নেই',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'উপরের "ম্যানুয়াল বাটন"-এ ট্যাপ করে পরীক্ষা করুন অথবা কল আসলে ভাসমান বাটনে ক্লিক করুন।',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13),
                  ),
                ],
              ),
            )
          else
            for (final rec in filtered) _buildRecordingCard(rec),
        ],
      ),
    );
  }

  Widget _buildRecordingCard(RecordingItem rec) {
    final active = _playingPath == rec.path;
    final badgeCol = _badgeColor(rec.appSource);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        leading: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => _playRecording(rec),
          child: CircleAvatar(
            radius: 23,
            backgroundColor: active ? Theme.of(context).colorScheme.primary : badgeCol.withAlpha(45),
            child: Icon(
              active && _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: active ? Colors.white : badgeCol,
              size: 28,
            ),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                rec.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.2),
              ),
            ),
            if (rec.isBackedUp)
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Tooltip(
                  message: 'Telegram-এ ব্যাকআপ করা আছে',
                  child: Icon(Icons.cloud_done_rounded, size: 16, color: Color(0xFF10B981)),
                ),
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeCol.withAlpha(35),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  rec.appSource,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: badgeCol),
                ),
              ),
              Text(_formatDuration(rec.durationMs), style: const TextStyle(fontSize: 12)),
              Text(_formatSize(rec.sizeBytes), style: const TextStyle(fontSize: 12)),
              Text(_formatDate(rec.timestamp), style: const TextStyle(fontSize: 11.5)),
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'WhatsApp / IMO / অন্যান্য জায়গায় শেয়ার করুন',
              icon: const Icon(Icons.share_rounded, size: 21),
              onPressed: () => _shareRecording(rec),
            ),
            PopupMenuButton<String>(
              onSelected: (action) {
                if (action == 'share') _shareRecording(rec);
                if (action == 'tg_backup') _uploadSingleToTelegram(rec);
                if (action == 'rename') _showRenameDialog(rec);
                if (action == 'delete') _confirmDelete(rec);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'share',
                  child: ListTile(leading: Icon(Icons.share_rounded), title: Text('শেয়ার (WhatsApp / IMO)')),
                ),
                PopupMenuItem(
                  value: 'tg_backup',
                  child: ListTile(
                    leading: Icon(Icons.cloud_upload_rounded, color: Color(0xFF0EA5E9)),
                    title: Text('Telegram-এ ব্যাকআপ'),
                  ),
                ),
                PopupMenuItem(
                  value: 'rename',
                  child: ListTile(leading: Icon(Icons.edit_rounded), title: Text('নাম বদলান')),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                    title: Text('ডিলিট', style: TextStyle(color: Colors.redAccent)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniPlayer() {
    final matches = _recordings.where((e) => e.path == _playingPath);
    final currentRec = matches.isNotEmpty ? matches.first : null;
    final maxMs = _durationMs > 0 ? _durationMs.toDouble() : 1.0;
    final posMs = _positionMs.toDouble().clamp(0.0, maxMs);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  currentRec?.name ?? 'প্লে হচ্ছে...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
              if (currentRec != null)
                IconButton(
                  tooltip: 'শেয়ার করুন',
                  icon: const Icon(Icons.share_rounded, size: 22),
                  onPressed: () => _shareRecording(currentRec),
                ),
              IconButton(
                icon: Icon(_isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled, size: 32),
                onPressed: () async {
                  if (_isPlaying) {
                    await NativeBridge.pauseAudio();
                  } else {
                    await NativeBridge.resumeAudio();
                  }
                  await _syncPlaybackState();
                },
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () async {
                  await NativeBridge.stopAudio();
                  setState(() => _playingPath = null);
                },
              ),
            ],
          ),
          Row(
            children: [
              Text(_formatDuration(_positionMs), style: const TextStyle(fontSize: 11)),
              Expanded(
                child: Slider(
                  value: posMs,
                  min: 0,
                  max: maxMs,
                  onChanged: (v) => NativeBridge.seekAudio(v.toInt()),
                ),
              ),
              Text(_formatDuration(_durationMs), style: const TextStyle(fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // TAB 2: Permissions Status
  // -------------------------------------------------------------------------
  Widget _buildSetupTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'প্রয়োজনীয় পারমিশন চালু করুন',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        const Text(
          'স্থায়ী স্টোরেজ (আনইনস্টল ও ডাটা ক্লিয়ারেও রেকর্ডিং সুরক্ষিত রাখতে) এবং কল ডিটেকশনের জন্য পারমিশনগুলো চালু করুন:',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 14),

        _permCard(
          title: '১. স্থায়ী স্টোরেজ (All Files Access) ★',
          subtitle: 'Internal Storage/Device Care ফোল্ডারে সেভ হবে — আনইনস্টল বা Clear Data করলেও মুছবে না',
          granted: _perms['permanentStorage'] == true,
          icon: Icons.sd_storage_rounded,
          onTap: () => _launchExternalAction(() => NativeBridge.openAllFilesAccessSettings()),
        ),
        _permCard(
          title: '২. মাইক্রোফোন ও ফোন কল পারমিশন',
          subtitle: 'কল শনাক্ত করা এবং অডিও ক্যাপচারের জন্য আবশ্যক',
          granted: (_perms['mic'] == true) && (_perms['phone'] == true),
          icon: Icons.mic_rounded,
          onTap: () async {
            await _launchExternalAction(() => NativeBridge.requestBasicPermissions());
            Future.delayed(const Duration(seconds: 1), () => _refreshAll(silent: true));
          },
        ),
        _permCard(
          title: '৩. ভাসমান আইকন (Display Over Other Apps)',
          subtitle: 'কল স্ক্রিনের ওপর ভাসমান বাটন দেখানোর জন্য আবশ্যক',
          granted: _perms['overlay'] == true,
          icon: Icons.layers_rounded,
          onTap: () => _launchExternalAction(() => NativeBridge.openOverlaySettings()),
        ),
        _permCard(
          title: '৪. অ্যাক্সেসিবিলিটি সার্ভিস (WhatsApp & IMO)',
          subtitle: 'Installed Apps -> Device Care Helper চালু করুন',
          granted: _perms['accessibility'] == true,
          icon: Icons.accessibility_new_rounded,
          onTap: () => _launchExternalAction(() => NativeBridge.openAccessibilitySettings()),
        ),
        _permCard(
          title: '৫. ব্যাটারি অপ্টিমাইজেশন বন্ধ রাখুন',
          subtitle: 'ব্যাকগ্রাউন্ডে সার্ভিস যেন বন্ধ না হয়',
          granted: _perms['battery'] == true,
          icon: Icons.battery_charging_full_rounded,
          onTap: () => _launchExternalAction(() => NativeBridge.openBatterySettings()),
        ),
        _permCard(
          title: '৬. ইন-অ্যাপ আপডেট ইনস্টল পারমিশন',
          subtitle: 'GitHub থেকে সরাসরি নতুন ভার্সন ইনস্টল করার জন্য',
          granted: _perms['installPackages'] == true,
          icon: Icons.system_update_alt_rounded,
          onTap: () => _launchExternalAction(() => NativeBridge.openInstallUnknownAppsSettings()),
        ),
      ],
    );
  }

  Widget _permCard({
    required String title,
    required String subtitle,
    required bool granted,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: granted ? const Color(0xFF10B981).withAlpha(40) : Colors.amber.withAlpha(40),
          child: Icon(icon, color: granted ? const Color(0xFF10B981) : Colors.amber),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
        trailing: granted
            ? const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981))
            : FilledButton.tonal(
                onPressed: onTap,
                child: const Text('চালু করুন'),
              ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // TAB 3: Clean Professional Settings Hub (5 Organized Categories)
  // -------------------------------------------------------------------------
  Widget _buildSettingsHubTab() {
    final lockOn = _settings['app_lock_enabled'] == true;
    final tgOn = _settings['tg_backup_enabled'] == true;
    final tgConfigured = ((_settings['tg_bot_token'] ?? '').toString().isNotEmpty) &&
        ((_settings['tg_channel_id'] ?? '').toString().isNotEmpty);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Quick Master Switch Tile right at top of Settings too
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: SwitchListTile(
            secondary: CircleAvatar(
              backgroundColor: (_isMasterOn ? const Color(0xFF10B981) : Colors.blueGrey).withAlpha(38),
              child: Icon(
                Icons.power_settings_new_rounded,
                color: _isMasterOn ? const Color(0xFF10B981) : Colors.blueGrey,
              ),
            ),
            title: const Text('অটো সার্ভিস মাস্টার সুইচ', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(_isMasterOn ? 'চালু আছে (কল আসলেই কাজ করবে)' : 'সম্পূর্ণ বন্ধ আছে (OFF)'),
            value: _isMasterOn,
            onChanged: _toggleMasterSwitch,
          ),
        ),
        const SizedBox(height: 12),

        // 5 Clean Categorized Menu Items
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Column(
            children: [
              _settingsMenuTile(
                icon: Icons.lock_rounded,
                color: const Color(0xFF10B981),
                title: 'নিরাপত্তা ও অ্যাপ লক',
                subtitle: lockOn
                    ? 'লক চালু আছে • ফিঙ্গারপ্রিন্ট / ৪-ডিজিট পিন'
                    : 'লক বন্ধ আছে • ট্যাপ করে চালু করুন',
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SecuritySettingsPage(
                        settings: _settings,
                        deviceBiometricAvailable: _deviceBiometricAvailable,
                        onSaveSetting: _updateSetting,
                        onToggleAppLock: _toggleAppLock,
                        onSetPin: _showSetPinDialog,
                      ),
                    ),
                  );
                  _refreshAll(silent: true);
                },
              ),
              const Divider(height: 1, indent: 64),
              _settingsMenuTile(
                icon: Icons.phone_in_talk_rounded,
                color: const Color(0xFF0EA5E9),
                title: 'কলিং অ্যাপস ও ডিটেকশন',
                subtitle: 'WhatsApp, IMO, Telegram, Messenger ও সিম কল',
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CallingAppsSettingsPage(
                        settings: _settings,
                        onSaveSetting: _updateSetting,
                      ),
                    ),
                  );
                  _refreshAll(silent: true);
                },
              ),
              const Divider(height: 1, indent: 64),
              _settingsMenuTile(
                icon: Icons.graphic_eq_rounded,
                color: const Color(0xFF8B5CF6),
                title: 'অডিও ও ভাসমান বাটন',
                subtitle: 'ভয়েস সোর্স, অটো স্পিকার, অটো স্টার্ট ও হাইড',
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AudioBubbleSettingsPage(
                        settings: _settings,
                        onSaveSetting: _updateSetting,
                      ),
                    ),
                  );
                  _refreshAll(silent: true);
                },
              ),
              const Divider(height: 1, indent: 64),
              _settingsMenuTile(
                icon: Icons.cloud_upload_rounded,
                color: const Color(0xFF3B82F6),
                title: 'স্টোরেজ ও টেলিগ্রাম ব্যাকআপ',
                subtitle: tgOn && tgConfigured
                    ? 'Telegram অটো-ব্যাকআপ চালু ✓ (${_pendingTelegramCount}টি পেন্ডিং)'
                    : 'স্থায়ী Device Care ফোল্ডার ও ফ্রি Telegram ব্যাকআপ',
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => StorageBackupSettingsPage(
                        settings: _settings,
                        folderInfo: _folderInfo,
                        pendingCount: _pendingTelegramCount,
                        onSaveSetting: _updateSetting,
                        onOpenFolderSheet: _openDeviceCareFolderSheet,
                        onRefreshParent: () => _refreshAll(silent: true),
                      ),
                    ),
                  );
                  _refreshAll(silent: true);
                },
              ),
              const Divider(height: 1, indent: 64),
              _settingsMenuTile(
                icon: Icons.system_update_rounded,
                color: const Color(0xFFF59E0B),
                title: 'অ্যাপিয়ারেন্স ও আপডেট',
                subtitle: 'থিম • ভার্সন v$_versionName (Build $_versionCode)',
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AboutUpdateSettingsPage(
                        settings: _settings,
                        darkMode: widget.darkMode,
                        versionName: _versionName,
                        versionCode: _versionCode,
                        onThemeChanged: widget.onThemeChanged,
                        onSaveSetting: _updateSetting,
                        onCheckUpdate: () => _checkForUpdate(manual: true),
                      ),
                    ),
                  );
                  _refreshAll(silent: true);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _settingsMenuTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      leading: CircleAvatar(
        radius: 21,
        backgroundColor: color.withAlpha(35),
        child: Icon(icon, color: color, size: 22),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}
