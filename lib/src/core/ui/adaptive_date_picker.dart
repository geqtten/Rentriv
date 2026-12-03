import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

Future<DateTime?> showAdaptiveDatePicker(
  BuildContext context, {
  required String title,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  final first = DateUtils.dateOnly(firstDate);
  final last = DateUtils.dateOnly(lastDate);
  final initial = DateUtils.dateOnly(initialDate);
  final start = initial.isBefore(first)
      ? first
      : initial.isAfter(last)
      ? last
      : initial;

  if (Theme.of(context).platform == TargetPlatform.iOS) {
    return showCupertinoModalPopup<DateTime>(
      context: context,
      builder: (context) => _DateWheelSheet(
        title: title,
        initialDate: start,
        firstDate: first,
        lastDate: last,
      ),
    );
  }

  return showDatePicker(
    context: context,
    helpText: title,
    initialDate: start,
    firstDate: first,
    lastDate: last,
    cancelText: 'Отмена',
    confirmText: 'Готово',
  );
}

class _DateWheelSheet extends StatefulWidget {
  const _DateWheelSheet({
    required this.title,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
  });

  final String title;
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;

  @override
  State<_DateWheelSheet> createState() => _DateWheelSheetState();
}

class _DateWheelSheetState extends State<_DateWheelSheet> {
  late DateTime _date = widget.initialDate;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
    clipBehavior: Clip.antiAlias,
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Отмена', textAlign: TextAlign.center),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Expanded(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
                  onPressed: () => Navigator.pop(context, _date),
                  child: const Text(
                    'Готово',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          const Divider(),
          SizedBox(
            height: 216,
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.date,
              initialDateTime: widget.initialDate,
              minimumDate: widget.firstDate,
              maximumDate: widget.lastDate,
              onDateTimeChanged: (value) => _date = DateUtils.dateOnly(value),
            ),
          ),
        ],
      ),
    ),
  );
}
