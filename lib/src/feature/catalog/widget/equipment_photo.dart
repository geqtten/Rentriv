import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/ui/theme.dart';
import '../data/catalog_repository.dart';
import '../model/equipment.dart';

class EquipmentCover extends StatefulWidget {
  const EquipmentCover(this.equipment, {super.key, required this.repository});
  final Equipment equipment;
  final CatalogRepository repository;

  @override
  State<EquipmentCover> createState() => _EquipmentCoverState();
}

class _EquipmentCoverState extends State<EquipmentCover> {
  late Future<Uint8List> _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant EquipmentCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.equipment.coverKey != oldWidget.equipment.coverKey) _load();
  }

  void _load() => _bytes = widget.repository.cover(widget.equipment.id);

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: AspectRatio(
      aspectRatio: 1.65,
      child: FutureBuilder(
        future: _bytes,
        builder: (context, snapshot) {
          if (snapshot.data case final image?) {
            return Image.memory(image, fit: BoxFit.cover);
          }
          return const ColoredBox(
            color: accentTint,
            child: Center(child: Icon(Icons.image_outlined, color: muted)),
          );
        },
      ),
    ),
  );
}
