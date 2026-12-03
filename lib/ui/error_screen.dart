import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shown when something fails at startup or anywhere uncaught, so the app
/// shows the real error instead of closing.
class ErrorApp extends StatelessWidget {
  const ErrorApp({super.key, required this.details});

  final String details;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        appBar: AppBar(title: const Text('حصل خطأ')),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('صوّر الشاشة دي أو انسخ النص وابعته.'),
                const SizedBox(height: 8),
                Builder(
                  builder: (context) => FilledButton.icon(
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('نسخ الخطأ'),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: details));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم النسخ')),
                        );
                      }
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      details,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
