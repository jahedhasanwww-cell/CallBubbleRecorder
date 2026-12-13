import 'dart:async';
import 'package:flutter/material.dart';
import 'config/app_config.dart';
import 'services/native_bridge.dart';
import 'services/update_service.dart';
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
  String _selectedFilter = 'All';
  String _searchQuery = '';
  bool _loading = true;

  String _versionName = '1.0.5';
  int _versionCode = 5;
  bool _checkingUpdate = false;
  bool _autoCheckedOnce = false;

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
      if (_playingPath != null) {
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
    if (state == AppLifecycleState.resumed) {
      _refreshAll(silent: true);
    }
  }

  Future<void> _refreshAll({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => _loading = true);
    }
    try {
      // 100% local & offline reads — works instantaneously with zero internet
      final perms = await NativeBridge.getPermissionsStatus();
      final settings = await NativeBridge.getSettings();
      final recs = await NativeBridge.getRecordings();
      final ver = await NativeBridge.getAppVersion();

      if (!mounted) return;
      setState(() {
        _perms = perms;
        _settings = settings;
        _recordings = recs;
        _versionName = ver['versionName'] as String;
        _versionCode = ver['versionCode'] as int;
        _loading = false;
      });

      // Background update check only — silently ignored when offline
      if (!_autoCheckedOnce && (settings['auto_check_update'] != false)) {
        _autoCheckedOnce = true;
        unawaited(_checkForUpdate(manual: false));
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _isCoreSetupComplete =>
      (_perms['mic'] == true) &&
      (_perms['overlay'] == true) &&
      (_perms['accessibility'] == true);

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
    final ok = await NativeBridge.shareRecording(item.path);
    if (!ok) {
      _showSnack('শেয়ার মেনু ওপেন করা যায়নি');
    }
  }

  Future<void> _exportRecording(RecordingItem item) async {
    final res = await NativeBridge.exportRecording(item.path);
    if (res != 'ERROR' && res != 'NOT_FOUND') {
      _showSnack('ফোনে সেভ হয়েছে: $res ✓');
    } else {
      _showSnack('এক্সপোর্ট করা যায়নি');
    }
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
          builder: (_) => UpdateDialog(info: info),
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
        content: Text('"${item.name}" স্থায়ীভাবে মুছে যাবে।'),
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
    final pages = [
      _buildArchiveTab(),
      _buildSetupTab(),
      _buildSettingsTab(),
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
          IconButton(
            tooltip: 'ভাসমান বাটন টেস্ট করুন',
            icon: const Icon(Icons.layers_rounded),
            onPressed: () async {
              final ok = await NativeBridge.showTestBubble();
              if (!ok) {
                _showSnack('আগে "ভাসমান আইকন (Overlay)" পারমিশন চালু করুন');
                setState(() => _tabIndex = 1);
              } else {
                _showSnack('ভাসমান বাটন চালু হয়েছে — ক্লিক করে টেস্ট করুন');
              }
            },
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
            label: 'আর্কাইভ',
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
  // TAB 1: Offline Local Archive (View, Play & Share Without Internet)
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

    return RefreshIndicator(
      onRefresh: () => _refreshAll(silent: true),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Discreet Device Care Status Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _isCoreSetupComplete
                    ? [const Color(0xFF064E3B), const Color(0xFF0F172A)]
                    : [const Color(0xFF7C2D12), const Color(0xFF0F172A)],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _isCoreSetupComplete
                    ? const Color(0xFF10B981).withAlpha(120)
                    : const Color(0xFFF59E0B).withAlpha(140),
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: _isCoreSetupComplete
                      ? const Color(0xFF10B981)
                      : const Color(0xFFF59E0B),
                  child: Icon(
                    _isCoreSetupComplete ? Icons.shield_rounded : Icons.warning_amber_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isCoreSetupComplete
                            ? 'সিস্টেম প্রোটেকশন চালু আছে ✓'
                            : 'পারমিশন সেটআপ বাকি আছে',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _isCoreSetupComplete
                            ? 'অফলাইনেও সব ফাইল শোনা ও WhatsApp/IMO-তে শেয়ার করা যাবে'
                            : 'সার্ভিস চালু করতে "স্ট্যাটাস" ট্যাবে গিয়ে পারমিশন দিন',
                        style: TextStyle(color: Colors.white.withAlpha(200), fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (!_isCoreSetupComplete)
                  FilledButton(
                    onPressed: () => setState(() => _tabIndex = 1),
                    child: const Text('সেটআপ'),
                  )
                else
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                    ),
                    onPressed: () async {
                      await NativeBridge.showTestBubble();
                      _showSnack('ভাসমান আইকন দেখানো হয়েছে');
                    },
                    child: const Text('টেস্ট'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Search Box
          TextField(
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'ফাইল খুঁজুন...',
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
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  Icon(Icons.folder_open_rounded,
                      size: 56, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 12),
                  const Text(
                    'এখনো কোনো সেভ করা ফাইল নেই',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'উপরের "টেস্ট" বাটনে চাপ দিয়ে ভাসমান বাটন পরীক্ষা করুন অথবা কল আসলে বাটনে ক্লিক করুন।',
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
        title: Text(
          rec.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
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
                if (action == 'export') _exportRecording(rec);
                if (action == 'rename') _showRenameDialog(rec);
                if (action == 'delete') _confirmDelete(rec);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'share',
                  child: ListTile(leading: Icon(Icons.share_rounded), title: Text('শেয়ার (WhatsApp / IMO)')),
                ),
                PopupMenuItem(
                  value: 'export',
                  child: ListTile(leading: Icon(Icons.save_alt_rounded), title: Text('ফোনের Music-এ সেভ')),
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
  // TAB 2: Permissions Setup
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
          'WhatsApp, IMO ও রেগুলার কল আসলে সাথে সাথে ভাসমান আইকন পাওয়ার জন্য নিচের পারমিশনগুলো একবার চালু করে নিন:',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 14),

        _permCard(
          title: '১. মাইক্রোফোন ও ফোন কল পারমিশন',
          subtitle: 'কল শনাক্ত করা এবং অডিও ক্যাপচারের জন্য আবশ্যক',
          granted: (_perms['mic'] == true) && (_perms['phone'] == true),
          icon: Icons.mic_rounded,
          onTap: () async {
            await NativeBridge.requestBasicPermissions();
            Future.delayed(const Duration(seconds: 1), () => _refreshAll(silent: true));
          },
        ),
        _permCard(
          title: '২. ভাসমান আইকন (Display Over Other Apps)',
          subtitle: 'কল স্ক্রিনের ওপর ভাসমান বাটন দেখানোর জন্য আবশ্যক',
          granted: _perms['overlay'] == true,
          icon: Icons.layers_rounded,
          onTap: () => NativeBridge.openOverlaySettings(),
        ),
        _permCard(
          title: '৩. অ্যাক্সেসিবিলিটি সার্ভিস (WhatsApp & IMO)',
          subtitle: 'Installed Apps -> Device Care Helper চালু করুন',
          granted: _perms['accessibility'] == true,
          icon: Icons.accessibility_new_rounded,
          onTap: () => NativeBridge.openAccessibilitySettings(),
        ),
        _permCard(
          title: '৪. ব্যাটারি অপ্টিমাইজেশন বন্ধ রাখুন',
          subtitle: 'ব্যাকগ্রাউন্ডে সার্ভিস যেন বন্ধ না হয়',
          granted: _perms['battery'] == true,
          icon: Icons.battery_charging_full_rounded,
          onTap: () => NativeBridge.openBatterySettings(),
        ),
        _permCard(
          title: '৫. ইন-অ্যাপ আপডেট ইনস্টল পারমিশন',
          subtitle: 'GitHub থেকে সরাসরি নতুন ভার্সন ইনস্টল করার জন্য',
          granted: _perms['installPackages'] == true,
          icon: Icons.system_update_alt_rounded,
          onTap: () => NativeBridge.openInstallUnknownAppsSettings(),
        ),

        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withAlpha(22),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Theme.of(context).colorScheme.primary.withAlpha(70)),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'উভয় পাশের ভয়েস পরিষ্কার পাওয়ার টিপস:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              SizedBox(height: 6),
              Text(
                '• অ্যান্ড্রয়েড ১০+ ফোনে সিকিউরিটির কারণে কিছু ফোনে অপর পাশের ভয়েস কম শোনা যেতে পারে।\n'
                '• রেকর্ডিং চলাকালীন ভাসমান পিলের ভেতরে থাকা "SPK" বাটনে ১ ক্লিক করে স্পিকার চালু করলে উভয় পাশের কথা একদম পরিষ্কার রেকর্ড হবে।\n'
                '• সেটিংস থেকে Audio Source (Voice Recognition / Voice Communication / Mic) পরিবর্তন করে আপনার ফোনের জন্য সেরা অপশনটি বেছে নিতে পারবেন।\n'
                '• ইন্টারনেট না থাকলেও এই অ্যাপের আর্কাইভ থেকে সব ফাইল দেখা, শোনা ও ফোনে সেভ করা যাবে।\n'
                '• প্রতিটি ফাইলের পাশে থাকা শেয়ার আইকনে চাপ দিয়ে সরাসরি WhatsApp, IMO বা যেকোনো অ্যাপে পাঠাতে পারবেন.',
                style: TextStyle(fontSize: 12.5, height: 1.45),
              ),
            ],
          ),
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
  // TAB 3: Settings & In-App Auto Update
  // -------------------------------------------------------------------------
  Widget _buildSettingsTab() {
    final audioSource = (_settings['audio_source'] ?? 'auto').toString();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _sectionTitle('অ্যাপ মনিটরিং'),
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('মাস্টার সুইচ (অটো ভাসমান আইকন)'),
                subtitle: const Text('কল আসলেই ভাসমান আইকন দেখাবে'),
                value: _settings['enable_service'] != false,
                onChanged: (v) => _updateSetting('enable_service', v),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('রেগুলার সিম কল (Phone Call)'),
                value: _settings['enable_phone'] != false,
                onChanged: (v) => _updateSetting('enable_phone', v),
              ),
              SwitchListTile(
                title: const Text('WhatsApp'),
                value: _settings['enable_whatsapp'] != false,
                onChanged: (v) => _updateSetting('enable_whatsapp', v),
              ),
              SwitchListTile(
                title: const Text('WhatsApp Business'),
                value: _settings['enable_whatsapp_biz'] != false,
                onChanged: (v) => _updateSetting('enable_whatsapp_biz', v),
              ),
              SwitchListTile(
                title: const Text('IMO'),
                value: _settings['enable_imo'] != false,
                onChanged: (v) => _updateSetting('enable_imo', v),
              ),
              SwitchListTile(
                title: const Text('Telegram'),
                value: _settings['enable_telegram'] != false,
                onChanged: (v) => _updateSetting('enable_telegram', v),
              ),
              SwitchListTile(
                title: const Text('Messenger'),
                value: _settings['enable_messenger'] != false,
                onChanged: (v) => _updateSetting('enable_messenger', v),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),
        _sectionTitle('অডিও ও ইন্টারফেস সেটিংস'),
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              ListTile(
                title: const Text('Audio Source (ভয়েস সোর্স)'),
                subtitle: const Text('উভয় পাশের ভয়েসের জন্য সেরা মোড বেছে নিন'),
                trailing: DropdownButton<String>(
                  value: audioSource,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'auto', child: Text('Auto Smart')),
                    DropdownMenuItem(value: 'voice_recognition', child: Text('Voice Recognition')),
                    DropdownMenuItem(value: 'voice_communication', child: Text('Voice Comm.')),
                    DropdownMenuItem(value: 'mic', child: Text('Microphone')),
                    DropdownMenuItem(value: 'voice_call', child: Text('Voice Call')),
                  ],
                  onChanged: (v) {
                    if (v != null) _updateSetting('audio_source', v);
                  },
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('শুরু হলে অটো স্পিকার চালু'),
                subtitle: const Text('অপর পাশের ভয়েস আরও স্পষ্ট করতে সাহায্য করে'),
                value: _settings['auto_speaker'] == true,
                onChanged: (v) => _updateSetting('auto_speaker', v),
              ),
              SwitchListTile(
                title: const Text('কল কাটলে আইকন অটো লুকাবে'),
                subtitle: const Text('কল শেষ হলে অটো সেভ হয়ে আইকন চলে যাবে'),
                value: _settings['auto_hide'] != false,
                onChanged: (v) => _updateSetting('auto_hide', v),
              ),
              SwitchListTile(
                title: const Text('কল আসলেই অটো স্টার্ট (ক্লিক ছাড়াই)'),
                subtitle: const Text('বন্ধ থাকলে ভাসমান আইকনে ক্লিক করলে শুরু হবে'),
                value: _settings['auto_record'] == true,
                onChanged: (v) => _updateSetting('auto_record', v),
              ),
              SwitchListTile(
                title: const Text('ডার্ক মোড (Dark Theme)'),
                value: widget.darkMode,
                onChanged: widget.onThemeChanged,
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),
        _sectionTitle('অটোমেটিক অ্যাপ আপডেট (GitHub)'),
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.verified_rounded),
                title: Text('বর্তমান ভার্সন: v$_versionName (Build $_versionCode)'),
                subtitle: Text('Repo: ${AppConfig.githubRepo}', style: const TextStyle(fontSize: 12)),
              ),
              SwitchListTile(
                title: const Text('অ্যাপ খুললেই অটো আপডেট চেক'),
                subtitle: const Text('ইন্টারনেট না থাকলে চুপচাপ অফলাইন মোডে চলবে'),
                value: _settings['auto_check_update'] != false,
                onChanged: (v) => _updateSetting('auto_check_update', v),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _checkingUpdate ? null : () => _checkForUpdate(manual: true),
                    icon: const Icon(Icons.system_update_rounded),
                    label: Text(_checkingUpdate ? 'চেক করা হচ্ছে...' : 'এখনই আপডেট চেক করুন'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
