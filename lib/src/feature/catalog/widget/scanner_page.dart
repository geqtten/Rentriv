import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../data/catalog_repository.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  final controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  final input = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    input.dispose();
    controller.dispose();
    super.dispose();
  }

  Future<void> find(String value, {required bool manual}) async {
    final query = value.trim();
    if (busy || query.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final catalog = context.read<CatalogRepository>();
      final item = await (manual ? catalog.resolveManualCode(query) : catalog.resolveQr(query));
      if (!mounted) return;
      context.pushReplacement('/equipment/${item.id}');
    } catch (failure) {
      if (mounted) setState(() => error = failure.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Сканировать QR'),
      actions: [
        IconButton(
          tooltip: 'Фонарик',
          onPressed: controller.toggleTorch,
          icon: const Icon(Icons.flashlight_on_outlined),
        ),
      ],
    ),
    body: PageBody(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(round),
          child: SizedBox(
            height: 290,
            child: MobileScanner(
              controller: controller,
              onDetect: (capture) {
                if (capture.barcodes.firstOrNull?.rawValue case final value?) {
                  find(value, manual: false);
                }
              },
              errorBuilder: (context, error) => const Empty(
                'Камера недоступна',
                Icons.no_photography_outlined,
                description: 'Проверьте разрешение или введите инвентарный номер.',
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Наведите камеру на QR-метку оборудования.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: input,
          decoration: const InputDecoration(labelText: 'Инвентарный номер или QR-код'),
          textInputAction: TextInputAction.search,
          onSubmitted: (value) => find(value, manual: true),
        ),
        const SizedBox(height: 8),
        if (error != null) ...[
          Notice(error!, danger: true),
          const SizedBox(height: 8),
        ],
        FilledButton(
          onPressed: busy ? null : () => find(input.text, manual: true),
          child: Text(busy ? 'Поиск…' : 'Найти оборудование'),
        ),
      ],
    ),
  );
}
