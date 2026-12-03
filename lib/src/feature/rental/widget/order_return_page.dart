import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/model/equipment.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../bloc/order_return_bloc.dart';

class OrderReturnPage extends StatelessWidget {
  const OrderReturnPage({super.key, this.preselectedId});
  final String? preselectedId;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => OrderReturnBloc(repository: context.read()),
    child: _OrderReturnForm(preselectedId: preselectedId),
  );
}

class _OrderReturnForm extends StatefulWidget {
  const _OrderReturnForm({this.preselectedId});
  final String? preselectedId;

  @override
  State<_OrderReturnForm> createState() => _OrderReturnFormState();
}

class _OrderReturnFormState extends State<_OrderReturnForm> {
  final _form = GlobalKey<FormState>();
  final _reference = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  Equipment? _product;

  @override
  void initState() {
    super.initState();
    if (widget.preselectedId case final id?) _loadProduct(id);
  }

  @override
  void dispose() {
    _reference.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _loadProduct(String id) async {
    final workspace = context.read<WorkspaceBloc>().state.snapshot;
    _product = workspace?.equipment.where((product) => product.id == id).firstOrNull;
    if (_product != null) return;
    try {
      final product = await context.read<CatalogRepository>().equipment(id);
      if (mounted && _product == null) setState(() => _product = product);
    } on Object {
      if (mounted) message(context, 'Не удалось открыть карточку. Выберите товар из каталога.');
    }
  }

  Future<void> _pickProduct() async {
    final product = await openSheet<Equipment>(
      context,
      _ProductsPicker(
        repository: context.read<CatalogRepository>(),
        point: context.read<WorkspaceBloc>().state.point,
      ),
    );
    if (mounted && product != null) setState(() => _product = product);
  }

  void _start() {
    if (!_form.currentState!.validate()) return;
    final product = _product;
    if (product == null) {
      message(context, 'Выберите товар для возврата.');
      return;
    }
    context.read<OrderReturnBloc>().add(
      OrderReturnSubmitted((
        reference: _reference.text.trim(),
        equipmentId: product.id,
        quantity: int.parse(_quantity.text),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final offline = context.select((WorkspaceBloc bloc) => bloc.state.offline);
    return BlocConsumer<OrderReturnBloc, OrderReturnState>(
      listener: (context, state) {
        if (state case OrderReturnCreated(:final inspectionId)) {
          context.read<WorkspaceBloc>().add(const WorkspaceRequested());
          context.pushReplacement('/inspections/$inspectionId');
        }
      },
      builder: (context, state) {
        final busy = state is OrderReturnSubmitting;
        final product = _product;
        return Scaffold(
          appBar: AppBar(title: const Text('Возврат по заказу')),
          body: Form(
            key: _form,
            child: PageBody(
              children: [
                Text('Данные возврата', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _reference,
                  enabled: !busy,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Номер заказа'),
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? 'Введите номер заказа' : null,
                ),
                const SizedBox(height: 10),
                Surface(
                  onTap: busy || offline ? null : _pickProduct,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product?.name ?? 'Выбрать товар',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (product != null)
                              Text(_productSubtitle(product), style: const TextStyle(color: muted)),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: muted),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _quantity,
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  decoration: const InputDecoration(labelText: 'Количество'),
                  validator: (value) {
                    final amount = int.tryParse(value ?? '') ?? 0;
                    return amount < 1 ? 'Укажите количество от 1' : null;
                  },
                ),
                if (state case OrderReturnFailed(:final error)) ...[
                  const SizedBox(height: 12),
                  Notice(error.toString(), danger: true),
                ],
              ],
            ),
          ),
          bottomNavigationBar: ActionFooter(
            child: FilledButton(
              onPressed: busy || offline ? null : _start,
              child: Text(busy ? 'Создаём черновик…' : 'Начать осмотр'),
            ),
          ),
        );
      },
    );
  }
}

String _productSubtitle(Equipment product) => [
  if (product.sku.isNotEmpty) product.sku,
  if (product.sku.isEmpty || !product.inventoryNumber.startsWith('PRD-')) product.inventoryNumber,
  product.category,
  product.locationName,
].join(' · ');

class _ProductsPicker extends StatefulWidget {
  const _ProductsPicker({required this.repository, required this.point});

  final CatalogRepository repository;
  final String point;

  @override
  State<_ProductsPicker> createState() => _ProductsPickerState();
}

class _ProductsPickerState extends State<_ProductsPicker> {
  List<Equipment> _items = const [];
  String _query = '';
  String? _error;
  bool _loading = false, _hasMore = false;
  int _revision = 0;
  Timer? _searchTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    super.dispose();
  }

  void _search(String value, {bool immediate = false}) {
    _searchTimer?.cancel();
    final query = value.trim();
    if (query == _query) return;
    if (immediate) {
      _query = query;
      _load();
    } else {
      _searchTimer = Timer(const Duration(milliseconds: 280), () {
        _query = query;
        _load();
      });
    }
  }

  Future<void> _load({bool append = false}) async {
    final revision = ++_revision;
    setState(() {
      _loading = true;
      _error = null;
      if (!append) _items = const [];
    });
    try {
      final items = await widget.repository.search(
        query: _query,
        point: widget.point,
        offset: append ? _items.length : 0,
      );
      if (!mounted || revision != _revision) return;
      setState(() {
        _items = [..._items, ...items];
        _hasMore = items.length == 50;
      });
    } on Object catch (error) {
      if (mounted && revision == _revision) setState(() => _error = error.toString());
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Text('Товары', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 14),
      TextField(
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          hintText: 'Название, артикул или номер',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: _search,
        onSubmitted: (value) => _search(value, immediate: true),
      ),
      const SizedBox(height: 12),
      if (_error case final error?) Notice(error, danger: true),
      if (_items.isEmpty && !_loading && _error == null)
        const Empty('Товары не найдены', Icons.inventory_2_outlined),
      for (final item in _items) ...[
        Surface(
          onTap: () => Navigator.pop(context, item),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(item.name, style: Theme.of(context).textTheme.titleMedium),
              Text(_productSubtitle(item), style: const TextStyle(color: muted)),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
      if (_loading)
        const Center(child: CircularProgressIndicator())
      else if (_hasMore)
        OutlinedButton(onPressed: () => _load(append: true), child: const Text('Показать ещё')),
    ],
  );
}
