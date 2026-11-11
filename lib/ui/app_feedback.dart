import 'package:flutter/material.dart';

class AppFeedback {
  AppFeedback._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  static bool _downloadLimitDialogVisible = false;

  static void showSnack(String message) {
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static void showDownloadLimitDialog({required int limit}) {
    if (_downloadLimitDialogVisible) return;

    final context = navigatorKey.currentContext;
    if (context == null) {
      showSnack('Download limit reached. You can download up to $limit songs.');
      return;
    }

    _downloadLimitDialogVisible = true;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Download limit reached'),
        content: Text(
          'You can download up to $limit songs. '
          'Remove a downloaded song from Offline to free a slot.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    ).whenComplete(() {
      _downloadLimitDialogVisible = false;
    });
  }
}
