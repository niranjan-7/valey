import 'package:valey/core/motion/valey_haptics.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/security/recovery_code.dart';

/// Shows a freshly generated recovery code once, then asks for 3 random
/// words back to make sure it was written down. Pops with `true` when
/// confirmed. Can't be dismissed with the back button.
class RecoveryCodeScreen extends StatefulWidget {
  const RecoveryCodeScreen({super.key, required this.code, this.isReplacement = false});

  final RecoveryCode code;

  /// True when replacing an existing code from Security settings.
  final bool isReplacement;

  @override
  State<RecoveryCodeScreen> createState() => _RecoveryCodeScreenState();
}

class _RecoveryCodeScreenState extends State<RecoveryCodeScreen> {
  static const _bg = Color(0xFF090D16);
  static const _surface = Color(0xFF131D31);

  bool _confirming = false;
  late final List<int> _checkPositions; // 0-based
  final _controllers = List.generate(3, (_) => TextEditingController());
  String? _error;

  @override
  void initState() {
    super.initState();
    final rng = Random.secure();
    final picks = <int>{};
    while (picks.length < 3) {
      picks.add(rng.nextInt(RecoveryCode.wordCount));
    }
    _checkPositions = picks.toList()..sort();
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _confirm() {
    for (var i = 0; i < 3; i++) {
      final pos = _checkPositions[i];
      final typed = _controllers[i].text.trim().toLowerCase();
      if (typed != widget.code.words[pos]) {
        ValeyHaptics.heavy();
        setState(() => _error = 'Word #${pos + 1} doesn\'t match. Check what you wrote down.');
        return;
      }
    }
    ValeyHaptics.medium();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: _confirming ? _buildConfirm() : _buildWords(),
          ),
        ),
      ),
    );
  }

  Widget _buildWords() {
    final words = widget.code.words;
    return ListView(
      key: const ValueKey('words'),
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      children: [
        const Icon(Icons.key_rounded, color: Colors.amberAccent, size: 40),
        const SizedBox(height: 16),
        Text(
          widget.isReplacement ? 'Your new recovery code' : 'Your recovery code',
          style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Text(
          'If you forget your passcode, these 24 words are the only way back into your vault. '
          'Write them on paper, in order, and keep it somewhere safe. '
          'Valey never stores them and can\'t show them again.'
          '${widget.isReplacement ? '\n\nYour old recovery code no longer works.' : ''}',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14, height: 1.45),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white10),
          ),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: words.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisExtent: 34,
              crossAxisSpacing: 12,
            ),
            itemBuilder: (_, i) => Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    '${i + 1}.',
                    style: const TextStyle(color: Colors.white38, fontSize: 13),
                  ),
                ),
                Text(
                  words[i],
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Screenshots are blocked on this screen to protect the code.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 12),
        ),
        const SizedBox(height: 24),
        _primaryButton('I\'ve written them down', () => setState(() => _confirming = true)),
      ],
    );
  }

  Widget _buildConfirm() {
    return ListView(
      key: const ValueKey('confirm'),
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      children: [
        const Text(
          'Check your copy',
          style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Text(
          'Type these words from what you wrote down.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14),
        ),
        const SizedBox(height: 20),
        for (var i = 0; i < 3; i++) ...[
          TextField(
            controller: _controllers[i],
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: i < 2 ? TextInputAction.next : TextInputAction.done,
            onSubmitted: i == 2 ? (_) => _confirm() : null,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              labelText: 'Word #${_checkPositions[i] + 1}',
              labelStyle: const TextStyle(color: Colors.white60),
              filled: true,
              fillColor: _surface,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_error != null) ...[
          Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 8),
        _primaryButton('Confirm', _confirm),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() {
            _confirming = false;
            _error = null;
          }),
          child: const Text('Show the words again', style: TextStyle(color: Colors.lightBlueAccent)),
        ),
      ],
    );
  }

  Widget _primaryButton(String label, VoidCallback onPressed) => SizedBox(
        height: 50,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.lightBlueAccent.shade700,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: onPressed,
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        ),
      );
}
