import 'package:flutter/material.dart';

/// Asks before removing an attached proof; there is no undo.
Future<bool> confirmDeleteDocument(BuildContext context, String title) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete document?'),
      content: Text('"$title" will be removed from your vault permanently.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
        ),
      ],
    ),
  );
  return ok == true;
}
