import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shows [message] at the bottom of the screen.
void say(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Copies [text] for the clerk to paste into their own chat or notes app.
/// The app itself never sends anything.
Future<void> copyOut(BuildContext context, String text, String what) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    say(context, '$what copied. Paste it where you need it.');
  }
}

/// A yes/no question. Returns true only on an explicit yes.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String yes,
  bool destructive = false,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          style: destructive
              ? TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return answer ?? false;
}

/// `2026-10-01`.
String shortDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// A big figure with a caption, for the top of a screen.
class Headline extends StatelessWidget {
  const Headline({
    required this.caption,
    required this.value,
    this.detail,
    this.color,
    super.key,
  });

  final String caption;
  final String value;
  final String? detail;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(caption, style: t.bodyMedium),
          Text(value, style: t.headlineMedium?.copyWith(color: color)),
          if (detail != null) Text(detail!, style: t.bodyMedium),
        ],
      ),
    );
  }
}

/// A friendly empty state.
class EmptyNote extends StatelessWidget {
  const EmptyNote({required this.title, required this.body, super.key});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Text(title, style: t.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(body, style: t.bodyMedium, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
