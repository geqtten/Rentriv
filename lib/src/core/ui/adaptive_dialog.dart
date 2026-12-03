import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String body, {
  String confirmLabel = 'Подтвердить',
  bool destructive = false,
}) async {
  final confirmed = await _showAlert<bool>(
    context,
    title: title,
    content: Text(body, textAlign: TextAlign.center),
    confirmLabel: confirmLabel,
    destructive: destructive,
    cancelLabel: 'Отмена',
    onConfirm: (context) => Navigator.pop(context, true),
  );
  return confirmed ?? false;
}

Future<void> showInformationDialog(
  BuildContext context, {
  required String title,
  required Widget content,
}) => _showAlert<void>(
  context,
  title: title,
  content: content,
  confirmLabel: 'Закрыть',
  onConfirm: (context) => Navigator.pop(context),
);

Future<T?> _showAlert<T>(
  BuildContext context, {
  required String title,
  required Widget content,
  required String confirmLabel,
  required void Function(BuildContext) onConfirm,
  String? cancelLabel,
  bool destructive = false,
}) {
  final heading = Text(title, textAlign: TextAlign.center);
  if (Theme.of(context).platform == TargetPlatform.iOS) {
    return showCupertinoDialog<T>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: heading,
        content: content,
        actions: [
          if (cancelLabel != null)
            CupertinoDialogAction(
              isDefaultAction: destructive,
              onPressed: () => Navigator.pop(context),
              child: Text(cancelLabel),
            ),
          CupertinoDialogAction(
            isDefaultAction: !destructive,
            isDestructiveAction: destructive,
            onPressed: () => onConfirm(context),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  return showDialog<T>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: heading,
      content: content,
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        if (cancelLabel != null)
          TextButton(onPressed: () => Navigator.pop(context), child: Text(cancelLabel)),
        FilledButton(
          onPressed: () => onConfirm(context),
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error)
              : null,
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}
