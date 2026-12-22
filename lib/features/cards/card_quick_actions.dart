import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import '../../core/motion/valey_haptics.dart';
import '../../core/platform/dialer.dart';
import '../../core/security/biometric_gateway.dart';
import '../../core/security/clipboard_butler.dart';
import '../../data/models/card_item.dart';
import '../../data/models/institution.dart';
import 'screens/lost_wallet_screen.dart';

/// The few things you do with a card all the time, available without opening
/// it: copy the number, copy the CVV (after a fingerprint), call the bank's
/// card-block line. Used by the swipe tray (list) and the long-press sheet.
class CardQuickActions {
  const CardQuickActions._();

  static Future<void> copyNumber(BuildContext context, CardItem card) async {
    final messenger = ScaffoldMessenger.of(context);
    await ClipboardButler.instance.copySensitive(
      text: card.cardNumber,
      label: 'Card number',
      timeoutSeconds: 30,
      onCleared: () => messenger.showSnackBar(
        const SnackBar(content: Text('Card number cleared from clipboard for security.'), duration: Duration(seconds: 2)),
      ),
    );
    ValeyHaptics.light();
    messenger.showSnackBar(
      const SnackBar(content: Text('Card number copied. It clears in 30 seconds.'), duration: Duration(seconds: 2)),
    );
  }

  /// The CVV never leaves the vault without a fingerprint or device credential.
  static Future<void> copyCvv(BuildContext context, CardItem card) async {
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await BiometricGateway().authenticate(reason: 'Authenticate to copy the CVV');
    if (!outcome.ok) {
      final message = outcome.message;
      if (message != null) messenger.showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    await ClipboardButler.instance.copySensitive(
      text: card.cvv,
      label: 'CVV',
      timeoutSeconds: 30,
      onCleared: () => messenger.showSnackBar(
        const SnackBar(content: Text('CVV cleared from clipboard for security.'), duration: Duration(seconds: 2)),
      ),
    );
    ValeyHaptics.light();
    messenger.showSnackBar(
      const SnackBar(content: Text('CVV copied. It clears in 30 seconds.'), duration: Duration(seconds: 2)),
    );
  }

  /// Opens the dialer on this card's helpline (its own, else its bank's).
  static Future<void> callHelpline(BuildContext context, CardItem card, Institution? bank) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final own = card.helpline?.trim() ?? '';
    final fromBank = bank?.supportPhone?.trim() ?? '';
    final number = own.isNotEmpty ? own : fromBank;
    if (number.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          // Floating sits above the Add Card button instead of under it.
          behavior: SnackBarBehavior.floating,
          content: const Text('No helpline saved for this card.'),
          action: SnackBarAction(
            label: 'Add',
            onPressed: () => navigator.push(MaterialPageRoute(builder: (_) => const LostWalletScreen())),
          ),
        ),
      );
      return;
    }
    final ok = await Dialer.dial(number);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text("Couldn't open the dialer on this phone.")));
  }

  /// A frosted-glass sheet with the same actions, for a long-press in either view.
  static Future<void> showSheet({
    required BuildContext context,
    required CardItem card,
    required Institution? bank,
    required VoidCallback onTogglePin,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        Widget tile(IconData icon, String label, Future<void> Function() run) => ListTile(
              leading: Icon(icon, color: Colors.lightBlueAccent),
              title: Text(label),
              onTap: () {
                Navigator.pop(sheetContext);
                run();
              },
            );
        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              color: const Color(0xFF131D31).withValues(alpha: 0.82),
              child: SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${card.cardLabel}  ••••${card.lastFourDigits}',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    tile(card.isPinned ? Icons.push_pin : Icons.push_pin_outlined, card.isPinned ? 'Unpin' : 'Pin to top', () async => onTogglePin()),
                    tile(Icons.copy_rounded, 'Copy number', () => copyNumber(context, card)),
                    tile(Icons.lock_outline, 'Copy CVV', () => copyCvv(context, card)),
                    tile(Icons.call_rounded, 'Call card-block helpline', () => callHelpline(context, card, bank)),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
