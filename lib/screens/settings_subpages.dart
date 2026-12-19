import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../services/native_bridge.dart';

// ---------------------------------------------------------------------------
// 1. Security & App Lock Settings Page
// ---------------------------------------------------------------------------
class SecuritySettingsPage extends StatefulWidget {
  final Map<String, dynamic> settings;
  final bool deviceBiometricAvailable;
  final Future<void> Function(String key, dynamic value) onSaveSetting;
  final Future<void> Function(bool enable) onToggleAppLock;
  final Future<bool> Function() onSetPin;

  const SecuritySettingsPage({
    super.key,
    required this.settings,
    required this.deviceBiometricAvailable,
    required this.onSaveSetting,
    required this.onToggleAppLock,
    required this.onSetPin,
  });

  @override
  State<SecuritySettingsPage> createState() => _SecuritySettingsPageState();
}

class _SecuritySettingsPageState extends State<SecuritySettingsPage> {
  late Map<String, dynamic> _s;

  @override
  void initState() {
    super.initState();
    _s = Map<String, dynamic>.from(widget.settings);
  }

  Future<void> _reload() async {
    final fresh = await NativeBridge.getSettings();
    if (mounted) setState(() => _s = fresh);
  }

  @override
  Widget build(BuildContext context) {
    final lockEnabled = _s['app_lock_enabled'] == true;
    final hasPin = _s['has_custom_pin'] == true;

    return Scaffold(
      appBar: AppBar(title: const Text('নিরাপত্তা ও অ্যাপ লক')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.lock_rounded, color: Color(0xFF10B981)),
                  title: const Text('অ্যাপ লক চালু করুন', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('ফিঙ্গারপ্রিন্ট বা পিন ছাড়া কেউ ঢুকতে পারবে না'),
                  value: lockEnabled,
                  onChanged: (v) async {
                    await widget.onToggleAppLock(v);
                    await _reload();
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint_rounded),
                  title: const Text('ফোনের ফিঙ্গারপ্রিন্ট / স্ক্রিন লক'),
                  subtitle: Text(
                    widget.deviceBiometricAvailable
                        ? 'ফোনের বায়োমেট্রিক বা লক দিয়ে আনলক হবে'
                        : 'ফোনে স্ক্রিন লক সেট করা নেই (কাস্টম পিন ব্যবহার করুন)',
                  ),
                  value: _s['use_biometric'] != false && widget.deviceBiometricAvailable,
                  onChanged: widget.deviceBiometricAvailable
                      ? (v) async {
                          if (!v && !hasPin && lockEnabled) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('আগে ৪-ডিজিট পিন সেট করুন')),
                            );
                            return;
                          }
                          setState(() => _s['use_biometric'] = v);
                          await widget.onSaveSetting('use_biometric', v);
                        }
                      : null,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.pin_rounded),
                  title: Text(hasPin ? '৪-ডিজিট পিন পরিবর্তন করুন' : '৪-ডিজিট পিন সেট করুন'),
                  subtitle: Text(hasPin ? 'কাস্টম পিন সেট করা আছে ✓' : 'আলাদা ৪ সংখ্যার পিন সেট করুন'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await widget.onSetPin();
                    await _reload();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.exit_to_app_rounded),
                  title: const Text('অ্যাপ থেকে বের হলেই অটো লক'),
                  subtitle: const Text('মিনিমাইজ করলেই সাথে সাথে লক হয়ে যাবে'),
                  value: _s['lock_on_exit'] != false,
                  onChanged: (v) async {
                    setState(() => _s['lock_on_exit'] = v);
                    await widget.onSaveSetting('lock_on_exit', v);
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_off_rounded),
                  title: const Text('স্ক্রিনশট ও রিসেন্ট অ্যাপ প্রিভিউ লুকান'),
                  subtitle: const Text('Recent Apps লিস্টে অ্যাপের ভেতরের স্ক্রিন দেখাবে না'),
                  value: _s['secure_screen'] == true,
                  onChanged: (v) async {
                    setState(() => _s['secure_screen'] = v);
                    await widget.onSaveSetting('secure_screen', v);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Calling Apps & Detection Page
// ---------------------------------------------------------------------------
class CallingAppsSettingsPage extends StatefulWidget {
  final Map<String, dynamic> settings;
  final Future<void> Function(String key, dynamic value) onSaveSetting;

  const CallingAppsSettingsPage({
    super.key,
    required this.settings,
    required this.onSaveSetting,
  });

  @override
  State<CallingAppsSettingsPage> createState() => _CallingAppsSettingsPageState();
}

class _CallingAppsSettingsPageState extends State<CallingAppsSettingsPage> {
  late Map<String, dynamic> _s;

  @override
  void initState() {
    super.initState();
    _s = Map<String, dynamic>.from(widget.settings);
  }

  Future<void> _set(String k, bool v) async {
    setState(() => _s[k] = v);
    await widget.onSaveSetting(k, v);
  }

  @override
  Widget build(BuildContext context) {
    final masterOn = _s['enable_service'] != false;

    return Scaffold(
      appBar: AppBar(title: const Text('কলিং অ্যাপস ও ডিটেকশন')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            color: masterOn ? const Color(0xFF064E3B).withAlpha(110) : null,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: SwitchListTile(
              secondary: Icon(
                Icons.power_settings_new_rounded,
                color: masterOn ? const Color(0xFF10B981) : Colors.grey,
              ),
              title: const Text('মাস্টার সুইচ (অটো ভাসমান আইকন)', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                masterOn
                    ? 'চালু আছে — নিচের সিলেক্ট করা অ্যাপে কল আসলেই আইকন উঠবে'
                    : 'বন্ধ আছে — কল আসলেও কোনো আইকন উঠবে না (সম্পূর্ণ অফ)',
              ),
              value: masterOn,
              onChanged: (v) => _set('enable_service', v),
            ),
          ),
          const SizedBox(height: 14),
          Opacity(
            opacity: masterOn ? 1.0 : 0.45,
            child: Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('রেগুলার সিম কল (Phone Call)'),
                    value: _s['enable_phone'] != false,
                    onChanged: masterOn ? (v) => _set('enable_phone', v) : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('WhatsApp'),
                    value: _s['enable_whatsapp'] != false,
                    onChanged: masterOn ? (v) => _set('enable_whatsapp', v) : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('WhatsApp Business'),
                    value: _s['enable_whatsapp_biz'] != false,
                    onChanged: masterOn ? (v) => _set('enable_whatsapp_biz', v) : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('IMO'),
                    value: _s['enable_imo'] != false,
                    onChanged: masterOn ? (v) => _set('enable_imo', v) : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Telegram'),
                    value: _s['enable_telegram'] != false,
                    onChanged: masterOn ? (v) => _set('enable_telegram', v) : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Messenger'),
                    value: _s['enable_messenger'] != false,
                    onChanged: masterOn ? (v) => _set('enable_messenger', v) : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Audio & Floating Button Settings Page
// ---------------------------------------------------------------------------
class AudioBubbleSettingsPage extends StatefulWidget {
  final Map<String, dynamic> settings;
  final Future<void> Function(String key, dynamic value) onSaveSetting;

  const AudioBubbleSettingsPage({
    super.key,
    required this.settings,
    required this.onSaveSetting,
  });

  @override
  State<AudioBubbleSettingsPage> createState() => _AudioBubbleSettingsPageState();
}

class _AudioBubbleSettingsPageState extends State<AudioBubbleSettingsPage> {
  late Map<String, dynamic> _s;

  @override
  void initState() {
    super.initState();
    _s = Map<String, dynamic>.from(widget.settings);
  }

  Future<void> _set(String k, dynamic v) async {
    setState(() => _s[k] = v);
    await widget.onSaveSetting(k, v);
  }

  @override
  Widget build(BuildContext context) {
    final audioSource = (_s['audio_source'] ?? 'auto').toString();

    return Scaffold(
      appBar: AppBar(title: const Text('অডিও ও ভাসমান বাটন')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.graphic_eq_rounded, color: Color(0xFF0EA5E9)),
                  title: const Text('Audio Source (ভয়েস সোর্স)'),
                  subtitle: const Text('উভয় পাশের ভয়েস স্পষ্ট করার জন্য সেরা মোড'),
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
                      if (v != null) _set('audio_source', v);
                    },
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.volume_up_rounded),
                  title: const Text('শুরু হলে অটো স্পিকার চালু'),
                  subtitle: const Text('অপর পাশের কথা আরও পরিষ্কার শোনা যাবে'),
                  value: _s['auto_speaker'] == true,
                  onChanged: (v) => _set('auto_speaker', v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: const Text('কল কাটলে আইকন অটো লুকাবে'),
                  subtitle: const Text('কল শেষ হলে অটো সেভ হয়ে বাটন চলে যাবে'),
                  value: _s['auto_hide'] != false,
                  onChanged: (v) => _set('auto_hide', v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.play_circle_outline_rounded),
                  title: const Text('কল আসলেই অটো স্টার্ট (ক্লিক ছাড়াই)'),
                  subtitle: const Text('বন্ধ থাকলে ভাসমান আইকনে ক্লিক করলে শুরু হবে'),
                  value: _s['auto_record'] == true,
                  onChanged: (v) => _set('auto_record', v),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Storage & Private Telegram Auto-Backup Page
// ---------------------------------------------------------------------------
class StorageBackupSettingsPage extends StatefulWidget {
  final Map<String, dynamic> settings;
  final FolderInfo folderInfo;
  final int pendingCount;
  final Future<void> Function(String key, dynamic value) onSaveSetting;
  final VoidCallback onOpenFolderSheet;
  final Future<void> Function() onRefreshParent;

  const StorageBackupSettingsPage({
    super.key,
    required this.settings,
    required this.folderInfo,
    required this.pendingCount,
    required this.onSaveSetting,
    required this.onOpenFolderSheet,
    required this.onRefreshParent,
  });

  @override
  State<StorageBackupSettingsPage> createState() => _StorageBackupSettingsPageState();
}

class _StorageBackupSettingsPageState extends State<StorageBackupSettingsPage> {
  late Map<String, dynamic> _s;
  late TextEditingController _tokenCtrl;
  late TextEditingController _channelCtrl;
  bool _obscureToken = true;
  bool _testing = false;
  bool _syncing = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _s = Map<String, dynamic>.from(widget.settings);
    _tokenCtrl = TextEditingController(text: (_s['tg_bot_token'] ?? '').toString());
    _channelCtrl = TextEditingController(text: (_s['tg_channel_id'] ?? '').toString());
  }

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _channelCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveCredentials() async {
    final token = _tokenCtrl.text.trim();
    final cid = _channelCtrl.text.trim();
    await NativeBridge.saveSettings({
      'tg_bot_token': token,
      'tg_channel_id': cid,
    });
    setState(() {
      _s['tg_bot_token'] = token;
      _s['tg_channel_id'] = cid;
    });
    await widget.onRefreshParent();
  }

  Future<void> _testTelegram() async {
    await _saveCredentials();
    setState(() {
      _testing = true;
      _statusMsg = 'Telegram চ্যানেলে টেস্ট মেসেজ পাঠানো হচ্ছে...';
    });
    final res = await NativeBridge.testTelegramBackup(_tokenCtrl.text.trim(), _channelCtrl.text.trim());
    if (!mounted) return;
    setState(() {
      _testing = false;
      _statusMsg = res['message'] as String;
    });
    if (res['ok'] == true && _s['tg_backup_enabled'] != true) {
      await widget.onSaveSetting('tg_backup_enabled', true);
      setState(() => _s['tg_backup_enabled'] = true);
    }
  }

  Future<void> _syncAllNow() async {
    await _saveCredentials();
    setState(() {
      _syncing = true;
      _statusMsg = 'সব পেন্ডিং ফাইল Telegram চ্যানেলে ব্যাকআপ হচ্ছে...';
    });
    final res = await NativeBridge.syncTelegramBackup(manual: true);
    await widget.onRefreshParent();
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _statusMsg = res['message'] as String;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tgEnabled = _s['tg_backup_enabled'] == true;
    final wifiOnly = _s['tg_wifi_only'] == true;

    return Scaffold(
      appBar: AppBar(title: const Text('স্টোরেজ ও টেলিগ্রাম ব্যাকআপ')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Local Permanent Storage Section
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: ListTile(
              leading: Icon(
                Icons.folder_special_rounded,
                color: widget.folderInfo.isPermanent ? const Color(0xFF10B981) : Colors.amber,
                size: 28,
              ),
              title: Text(
                '${widget.folderInfo.folderName} স্থায়ী ফোল্ডার',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${widget.folderInfo.displayPath}\nমিউজিক প্লেয়ার থেকে লুকানো (.nomedia) ✓',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: widget.onOpenFolderSheet,
            ),
          ),

          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Row(
              children: [
                const Icon(Icons.cloud_upload_rounded, size: 18, color: Color(0xFF0EA5E9)),
                const SizedBox(width: 6),
                Text(
                  'প্রাইভেট Telegram অটো-ব্যাকআপ (আনলিমিটেড ফ্রি)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),

          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('অটো ক্লাউড ব্যাকআপ চালু করুন', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('কল শেষ হলেই (অফলাইনে থাকলে পরে নেট পেলেই) চ্যানেলে সেভ হবে'),
                    value: tgEnabled,
                    onChanged: (v) async {
                      await _saveCredentials();
                      setState(() => _s['tg_backup_enabled'] = v);
                      await widget.onSaveSetting('tg_backup_enabled', v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('শুধু Wi-Fi-তে অটো ব্যাকআপ'),
                    subtitle: const Text('বন্ধ থাকলে মোবাইল ডাটা ও Wi-Fi দুইটাতেই আপলোড হবে'),
                    value: wifiOnly,
                    onChanged: (v) async {
                      setState(() => _s['tg_wifi_only'] = v);
                      await widget.onSaveSetting('tg_wifi_only', v);
                    },
                  ),
                  const Divider(height: 20),

                  TextField(
                    controller: _tokenCtrl,
                    obscureText: _obscureToken,
                    decoration: InputDecoration(
                      labelText: 'Telegram Bot Token',
                      hintText: '7123456789:AAHxxxxxxxx...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureToken ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                        onPressed: () => setState(() => _obscureToken = !_obscureToken),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _channelCtrl,
                    keyboardType: TextInputType.text,
                    decoration: InputDecoration(
                      labelText: 'Private Channel ID',
                      hintText: '-100xxxxxxxxxx',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: (_testing || _syncing) ? null : _testTelegram,
                          icon: _testing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send_rounded, size: 18),
                          label: const Text('সেভ ও টেস্ট'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: (_testing || _syncing) ? null : _syncAllNow,
                          icon: _syncing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.cloud_sync_rounded, size: 18),
                          label: Text(widget.pendingCount > 0 ? 'ব্যাকআপ (${widget.pendingCount})' : 'সব ব্যাকআপ'),
                        ),
                      ),
                    ],
                  ),

                  if (_statusMsg != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary.withAlpha(24),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_statusMsg!, style: const TextStyle(fontSize: 12.5)),
                    ),
                  ],

                  const SizedBox(height: 10),
                  const Text(
                    'নিরাপত্তা নোট: আপনার Bot Token ও Channel ID শুধু আপনার ফোনেই সেভ থাকে—GitHub বা অন্য কোথাও যায় না।',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 5. Appearance & App Update Page
// ---------------------------------------------------------------------------
class AboutUpdateSettingsPage extends StatefulWidget {
  final Map<String, dynamic> settings;
  final bool darkMode;
  final String versionName;
  final int versionCode;
  final ValueChanged<bool> onThemeChanged;
  final Future<void> Function(String key, dynamic value) onSaveSetting;
  final Future<void> Function() onCheckUpdate;

  const AboutUpdateSettingsPage({
    super.key,
    required this.settings,
    required this.darkMode,
    required this.versionName,
    required this.versionCode,
    required this.onThemeChanged,
    required this.onSaveSetting,
    required this.onCheckUpdate,
  });

  @override
  State<AboutUpdateSettingsPage> createState() => _AboutUpdateSettingsPageState();
}

class _AboutUpdateSettingsPageState extends State<AboutUpdateSettingsPage> {
  late bool _dark;
  late bool _autoUpdate;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _dark = widget.darkMode;
    _autoUpdate = widget.settings['auto_check_update'] != false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('অ্যাপিয়ারেন্স ও আপডেট')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: SwitchListTile(
              secondary: const Icon(Icons.dark_mode_rounded),
              title: const Text('ডার্ক মোড (Dark Theme)'),
              value: _dark,
              onChanged: (v) {
                setState(() => _dark = v);
                widget.onThemeChanged(v);
              },
            ),
          ),
          const SizedBox(height: 14),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.verified_rounded, color: Color(0xFF10B981)),
                  title: Text('বর্তমান ভার্সন: v${widget.versionName} (Build ${widget.versionCode})'),
                  subtitle: Text('Repo: ${AppConfig.githubRepo}', style: const TextStyle(fontSize: 12)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('অ্যাপ খুললেই অটো আপডেট চেক'),
                  subtitle: const Text('ইন্টারনেট না থাকলে চুপচাপ অফলাইন মোডে চলবে'),
                  value: _autoUpdate,
                  onChanged: (v) async {
                    setState(() => _autoUpdate = v);
                    await widget.onSaveSetting('auto_check_update', v);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _checking
                          ? null
                          : () async {
                              setState(() => _checking = true);
                              await widget.onCheckUpdate();
                              if (mounted) setState(() => _checking = false);
                            },
                      icon: const Icon(Icons.system_update_rounded),
                      label: Text(_checking ? 'চেক করা হচ্ছে...' : 'এখনই আপডেট চেক করুন'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
