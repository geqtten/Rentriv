import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'theme.dart';

class Brand extends StatelessWidget {
  const Brand({super.key, this.light = false, this.size = 37});
  final bool light;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset('assets/brand/main_icon.png', width: size, height: size),
      const SizedBox(width: 9),
      Text(
        'Rentriv',
        style: TextStyle(
          color: light ? Colors.white : ink,
          fontSize: size * .62,
          letterSpacing: -.6,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(round),
      side: const BorderSide(color: stroke),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.onRefresh,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 28),
    this.respectBottomPadding = false,
    this.controller,
  });
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final EdgeInsets padding;
  final bool respectBottomPadding;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: respectBottomPadding
          ? padding.copyWith(bottom: padding.bottom + MediaQuery.paddingOf(context).bottom)
          : padding,
      children: children,
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class ActionFooter extends StatelessWidget {
  const ActionFooter({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: stroke)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(
    this.text, {
    super.key,
    this.icon = Icons.info_outline,
    this.danger = false,
    this.action,
  });
  final String text;
  final IconData icon;
  final bool danger;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: danger ? dangerTint : accentTint,
      borderRadius: BorderRadius.circular(13),
    ),
    child: Row(
      children: [
        Icon(icon, size: 20, color: danger ? Theme.of(context).colorScheme.error : accent),
        const SizedBox(width: 9),
        Expanded(child: Text(text)),
        ?action,
      ],
    ),
  );
}

class Empty extends StatelessWidget {
  const Empty(this.title, this.icon, {super.key, this.description});
  final String title;
  final String? description;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Surface(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Icon(icon, size: 34, color: muted),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (description != null) ...[
            const SizedBox(height: 6),
            Text(
              description!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted),
            ),
          ],
        ],
      ),
    ),
  );
}

class Status extends StatelessWidget {
  const Status(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, foreground, background) = switch (status) {
      'available' => ('Доступно', success, successTint),
      'rented' || 'issued' || 'active' => ('В аренде', warning, warningTint),
      'partial' => ('Частичный возврат', warning, warningTint),
      'return_draft' || 'order_return_draft' => ('Черновик возврата', warning, warningTint),
      'draft' || 'issue_draft' || 'reserved' => ('Черновик', warning, warningTint),
      'review' => ('На проверке', warning, warningTint),
      'unavailable' => ('Недоступно', danger, dangerTint),
      'closed' || 'returned' => ('Возвращено', success, successTint),
      'confirmed' || 'ready' => ('Подтверждён', success, successTint),
      _ => ('Отменён', muted, canvas),
    };
    return StatusBadge(label, foreground: foreground, background: background);
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.label, {super.key, required this.foreground, required this.background});
  final String label;
  final Color foreground, background;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(6)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: foreground),
      ),
    ),
  );
}

String dateLabel(Object? value, {bool withTime = false}) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return '—';
  return DateFormat(
    withTime ? 'd MMM, HH:mm' : 'd MMM yyyy',
    'ru',
  ).format(date.toLocal());
}

void message(BuildContext context, Object text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text.toString())));
}
