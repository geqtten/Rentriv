import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../data/inspection_repository.dart';
import '../model/inspection_draft.dart';

class LocalDraftsPage extends StatefulWidget {
  const LocalDraftsPage({super.key});

  @override
  State<LocalDraftsPage> createState() => _LocalDraftsPageState();
}

class _LocalDraftsPageState extends State<LocalDraftsPage> {
  late Future<List<LocalInspectionSummary>> _drafts;

  @override
  void initState() {
    super.initState();
    _drafts = context.read<InspectionRepository>().drafts();
  }

  Future<void> _refresh() async {
    final result = context.read<InspectionRepository>().drafts();
    setState(() => _drafts = result);
    try {
      await result;
    } on Object {
      // The FutureBuilder displays the storage error.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Черновики на устройстве')),
    body: FutureBuilder(
      future: _drafts,
      builder: (context, snapshot) {
        final items = snapshot.data ?? [];
        return PageBody(
          onRefresh: _refresh,
          children: [
            if (snapshot.hasError)
              const Notice(
                'Не удалось прочитать локальные черновики.',
                danger: true,
              )
            else if (snapshot.connectionState != ConnectionState.done)
              const Center(child: CircularProgressIndicator())
            else if (items.isEmpty)
              const Empty(
                'Сохранённых черновиков нет',
                Icons.edit_note_outlined,
              ),
            for (final item in items) ...[
              Surface(
                onTap: () async {
                  await context.push('/inspections/${item.id}');
                  if (mounted) await _refresh();
                },
                child: Row(
                  children: [
                    const Icon(Icons.edit_note_outlined),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            [
                              item.inventoryNumber,
                              item.locationName,
                              item.kind.label,
                            ].join(' · '),
                            style: const TextStyle(color: muted),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: muted),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    ),
  );
}
