import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/ui/adaptive_dialog.dart';
import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../bloc/inspection_bloc.dart';
import '../data/inspection_repository.dart';
import '../model/inspection.dart';
import '../model/inspection_draft.dart';
import 'inspection_camera.dart';
import 'inspection_form.dart';

class InspectionPhotos extends StatelessWidget {
  const InspectionPhotos({
    super.key,
    required this.draft,
    required this.progress,
    required this.editable,
    required this.lockedPhotos,
    required this.onPickerStateChanged,
  });
  final InspectionDraft draft;
  final InspectionProgressView progress;
  final bool editable, lockedPhotos;
  final ValueChanged<bool> onPickerStateChanged;

  Future<void> _pick(BuildContext context, String angle, {String? referenceId}) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Сделать снимок'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Выбрать из галереи'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !context.mounted) return;
    onPickerStateChanged(true);
    try {
      Uint8List? data;
      if (source == ImageSource.camera) {
        Uint8List? reference;
        if (referenceId != null) {
          try {
            reference = await context
                .read<InspectionRepository>()
                .photo(referenceId)
                .timeout(const Duration(seconds: 3));
          } on Exception {
            // Capture is still available if the previous photo could not be loaded.
          }
        }
        if (!context.mounted) return;
        data = await Navigator.of(context).push<Uint8List>(
          MaterialPageRoute(
            builder: (_) => InspectionCamera(angle: angle, reference: reference),
          ),
        );
      } else {
        final image = await ImagePicker().pickImage(
          source: source,
          maxWidth: 1800,
          maxHeight: 1800,
          imageQuality: 86,
          requestFullMetadata: false,
        );
        data = await image?.readAsBytes();
      }
      if (data == null || !context.mounted) return;
      if (!context.mounted) return;
      if (data.length > 8 * 1024 * 1024) {
        message(context, 'Фото должно занимать меньше 8 МБ.');
        return;
      }
      if (source == ImageSource.gallery) {
        final warning = await photoQualityWarning(data);
        if (!context.mounted) return;
        if (warning != null &&
            !await confirmAction(
              context,
              'Проверьте качество фото',
              warning,
              confirmLabel: 'Использовать снимок',
            )) {
          return;
        }
        if (!context.mounted) return;
      }
      final selection = InspectionPhotoSelection(
        angle: angle,
        bytes: data,
        source: source == ImageSource.camera ? PhotoSource.camera : PhotoSource.gallery,
      );
      context.read<InspectionBloc>().add(InspectionPhotoSelected(selection));
    } on Object {
      if (context.mounted) {
        message(
          context,
          'Не удалось открыть фото. Проверьте разрешения приложения.',
        );
      }
    } finally {
      onPickerStateChanged(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = draft.record;
    final isReturn = record.kind == InspectionKind.returnOfEquipment;
    final previous = {
      for (final photo in record.issuePhotos) photo.angle: photo.id,
    };
    final current = {for (final photo in record.photos) photo.angle: photo.id};
    final angles = {
      ...record.angles,
      ...current.keys,
      ...draft.photos.keys,
      if (isReturn) ...previous.keys,
    };
    final nextDefect = List.generate(
      6,
      (index) => 'Дефект ${index + 1}',
    ).where((angle) => !angles.contains(angle)).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InspectionSection(
          isReturn ? 'Фото до и после' : 'Фотографии',
          count: '${progress.photos} / ${progress.requiredPhotos}',
        ),
        for (final angle in angles) ...[
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(angle, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isReturn) ...[
                      Expanded(
                        child: InspectionPhotoView(
                          label: 'При выдаче',
                          id: previous[angle],
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: InspectionPhotoView(
                        label: isReturn ? 'При возврате' : 'Снимок',
                        id: current[angle],
                        pending: draft.photos[angle],
                      ),
                    ),
                  ],
                ),
                if (editable)
                  TextButton.icon(
                    onPressed: lockedPhotos && draft.photos[angle]?.revision != null
                        ? null
                        : () => _pick(context, angle, referenceId: previous[angle]),
                    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                    label: Text(
                      current.containsKey(angle) || draft.photos.containsKey(angle)
                          ? 'Заменить фото'
                          : 'Добавить фото',
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (editable && nextDefect != null)
          OutlinedButton.icon(
            onPressed: () => _pick(context, nextDefect),
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Добавить фото дефекта'),
          ),
      ],
    );
  }
}

class InspectionPhotoView extends StatefulWidget {
  const InspectionPhotoView({
    super.key,
    required this.label,
    this.id,
    this.pending,
  });
  final String label;
  final String? id;
  final PendingPhoto? pending;

  @override
  State<InspectionPhotoView> createState() => _InspectionPhotoViewState();
}

class _InspectionPhotoViewState extends State<InspectionPhotoView> {
  Future<Uint8List>? _file;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant InspectionPhotoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.pending != widget.pending) {
      _load();
    }
  }

  void _load() {
    final pending = widget.pending;
    final id = widget.id;
    _file = pending != null
        ? Future.value(pending.bytes)
        : id != null
        ? context.read<InspectionRepository>().photo(id)
        : null;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: AspectRatio(
          aspectRatio: 1.65,
          child: FutureBuilder(
            future: _file,
            builder: (context, snapshot) {
              if (snapshot.data case final bytes?) {
                return InkWell(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => Dialog(
                      child: InteractiveViewer(child: Image.memory(bytes)),
                    ),
                  ),
                  child: Image.memory(bytes, fit: BoxFit.cover),
                );
              }
              final pending = _file != null && snapshot.connectionState != ConnectionState.done;
              return ColoredBox(
                color: canvas,
                child: Center(
                  child: pending
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          snapshot.hasError ? Icons.cloud_off_outlined : Icons.image_outlined,
                          color: muted,
                        ),
                ),
              );
            },
          ),
        ),
      ),
      const SizedBox(height: 5),
      Text(
        '${widget.label}${widget.pending != null
            ? ' · локально'
            : widget.id == null
            ? ' · нет фото'
            : ''}',
        style: const TextStyle(color: muted, fontSize: 12),
      ),
    ],
  );
}
