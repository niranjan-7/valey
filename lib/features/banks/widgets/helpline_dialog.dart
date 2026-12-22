import 'package:flutter/material.dart';

/// Null if [value] is empty or looks like a phone number, otherwise the reason.
String? helplineProblem(String value) {
  final v = value.trim();
  if (v.isEmpty) return null;
  final digits = v.replaceAll(RegExp(r'\D'), '').length;
  if (!RegExp(r'^\+?[0-9 ()\-]+$').hasMatch(v) || digits < 3) {
    return 'Enter a phone number';
  }
  return null;
}

/// Asks for a card-block helpline number. Returns null if cancelled, or an
/// empty string to remove the saved number.
Future<String?> showHelplineDialog(BuildContext context, {String initial = ''}) {
  final ctrl = TextEditingController(text: initial);
  String? error;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('Card-block helpline', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: 'Phone number',
            helperText: "Copy it from your bank's official site or card.",
            helperMaxLines: 3,
            errorText: error,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final problem = helplineProblem(ctrl.text);
              if (problem != null) {
                setState(() => error = problem);
                return;
              }
              Navigator.pop(ctx, ctrl.text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}
