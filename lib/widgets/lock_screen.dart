import 'package:flutter/material.dart';
import '../services/native_bridge.dart';

class LockScreenOverlay extends StatefulWidget {
  final bool hasCustomPin;
  final bool useBiometric;
  final VoidCallback onUnlocked;

  const LockScreenOverlay({
    super.key,
    required this.hasCustomPin,
    required this.useBiometric,
    required this.onUnlocked,
  });

  @override
  State<LockScreenOverlay> createState() => _LockScreenOverlayState();
}

class _LockScreenOverlayState extends State<LockScreenOverlay> {
  String _enteredPin = '';
  String? _errorText;
  bool _authenticating = false;

  @override
  void initState() {
    super.initState();
    if (widget.useBiometric || !widget.hasCustomPin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _triggerBiometric();
      });
    }
  }

  Future<void> _triggerBiometric() async {
    if (_authenticating) return;
    setState(() {
      _authenticating = true;
      _errorText = null;
    });
    final res = await NativeBridge.authenticateBiometric();
    if (!mounted) return;
    setState(() => _authenticating = false);
    if (res == 'SUCCESS') {
      widget.onUnlocked();
    } else if (res == 'NOT_AVAILABLE' && !widget.hasCustomPin) {
      setState(() {
        _errorText = 'ফোনে কোনো ফিঙ্গারপ্রিন্ট বা স্ক্রিন লক সেট করা নেই';
      });
    }
  }

  Future<void> _onDigitTap(String digit) async {
    if (_enteredPin.length >= 4) return;
    setState(() {
      _enteredPin += digit;
      _errorText = null;
    });
    if (_enteredPin.length == 4) {
      final ok = await NativeBridge.verifyCustomPin(_enteredPin);
      if (!mounted) return;
      if (ok) {
        widget.onUnlocked();
      } else {
        setState(() {
          _enteredPin = '';
          _errorText = 'ভুল পিন! আবার চেষ্টা করুন';
        });
      }
    }
  }

  void _onBackspace() {
    if (_enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _errorText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFF0B1120),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0EA5E9), Color(0xFF10B981)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withAlpha(80),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.lock_rounded, color: Colors.white, size: 38),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Device Care লক করা আছে',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.hasCustomPin
                      ? 'অ্যাপ খুলতে ৪ সংখ্যার পিন অথবা ফিঙ্গারপ্রিন্ট দিন'
                      : 'অ্যাপ খুলতে ফোনের ফিঙ্গারপ্রিন্ট বা স্ক্রিন লক দিন',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withAlpha(175), fontSize: 13),
                ),
                const SizedBox(height: 24),

                if (widget.hasCustomPin) ...[
                  // 4 PIN Dots
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(4, (i) {
                      final filled = i < _enteredPin.length;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled ? const Color(0xFF10B981) : Colors.transparent,
                          border: Border.all(
                            color: filled ? const Color(0xFF10B981) : Colors.white38,
                            width: 2,
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 22,
                    child: _errorText != null
                        ? Text(
                            _errorText!,
                            style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                          )
                        : null,
                  ),
                  const SizedBox(height: 16),

                  // Numeric Keypad
                  SizedBox(
                    width: 270,
                    child: Column(
                      children: [
                        _buildRow(['1', '2', '3']),
                        const SizedBox(height: 12),
                        _buildRow(['4', '5', '6']),
                        const SizedBox(height: 12),
                        _buildRow(['7', '8', '9']),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            if (widget.useBiometric)
                              _iconKey(Icons.fingerprint_rounded, _triggerBiometric, color: const Color(0xFF10B981))
                            else
                              const SizedBox(width: 68, height: 68),
                            _digitKey('0'),
                            _iconKey(Icons.backspace_outlined, _onBackspace),
                          ],
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  if (_errorText != null) ...[
                    Text(
                      _errorText!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                  ],
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _triggerBiometric,
                    icon: const Icon(Icons.fingerprint_rounded, size: 26),
                    label: const Text(
                      'ফিঙ্গারপ্রিন্ট / ফোনের লক দিয়ে খুলুন',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
                if (widget.hasCustomPin && widget.useBiometric) ...[
                  const SizedBox(height: 18),
                  TextButton.icon(
                    onPressed: _triggerBiometric,
                    icon: Icon(Icons.fingerprint_rounded, color: cs.primary),
                    label: const Text('ফিঙ্গারপ্রিন্ট / ফোনের লক ব্যবহার করুন'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRow(List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: digits.map(_digitKey).toList(),
    );
  }

  Widget _digitKey(String digit) {
    return SizedBox(
      width: 68,
      height: 68,
      child: Material(
        color: const Color(0xFF162032),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => _onDigitTap(digit),
          child: Center(
            child: Text(
              digit,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _iconKey(IconData icon, VoidCallback onTap, {Color color = Colors.white70}) {
    return SizedBox(
      width: 68,
      height: 68,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Center(child: Icon(icon, color: color, size: 28)),
        ),
      ),
    );
  }
}
