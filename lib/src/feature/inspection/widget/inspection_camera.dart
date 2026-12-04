import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../../core/ui/widgets.dart';

class InspectionCamera extends StatefulWidget {
  const InspectionCamera({super.key, required this.angle, this.reference});

  final String angle;
  final Uint8List? reference;

  @override
  State<InspectionCamera> createState() => _InspectionCameraState();
}

class _InspectionCameraState extends State<InspectionCamera> with WidgetsBindingObserver {
  CameraController? _camera;
  Future<void> _transition = Future.value();
  Uint8List? _shot;
  String? _error, _quality;
  bool _overlay = true, _capturing = false, _active = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && _camera == null) return;
    _active = state == AppLifecycleState.resumed;
    _updateCamera();
  }

  void _updateCamera() {
    _transition = _transition.then((_) async {
      if (!mounted || !_active) {
        final camera = _camera;
        if (mounted) setState(() => _camera = null);
        await camera?.dispose();
        return;
      }
      if (_camera != null) return;
      CameraController? controller;
      try {
        final cameras = await availableCameras();
        if (!mounted || !_active) return;
        final camera =
            cameras.where((item) => item.lensDirection == CameraLensDirection.back).firstOrNull ??
            cameras.first;
        controller = CameraController(camera, ResolutionPreset.high, enableAudio: false);
        await controller.initialize();
        if (!mounted || !_active) {
          await controller.dispose();
          return;
        }
        setState(() {
          _camera = controller;
          _error = null;
        });
      } on Object {
        await controller?.dispose();
        if (mounted) setState(() => _error = 'Камера недоступна. Проверьте разрешения приложения.');
      }
    });
  }

  Future<void> _capture() async {
    final camera = _camera;
    if (camera == null || _capturing) return;
    setState(() => _capturing = true);
    XFile? file;
    try {
      file = await camera.takePicture();
      final bytes = await file.readAsBytes();
      if (bytes.length > 8 * 1024 * 1024) {
        if (mounted) message(context, 'Фото больше 8 МБ. Сделайте другой снимок.');
        return;
      }
      final quality = await photoQualityWarning(bytes);
      if (!mounted) return;
      setState(() {
        _shot = bytes;
        _quality = quality;
      });
    } on Object {
      if (mounted) message(context, 'Не удалось сохранить снимок. Попробуйте ещё раз.');
    } finally {
      if (file != null) {
        try {
          await File(file.path).delete();
        } on FileSystemException {
          // The platform can clean up its temporary capture.
        }
      }
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _active = false;
    final camera = _camera;
    _camera = null;
    unawaited(_transition.whenComplete(() => camera?.dispose()));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shot;
    final camera = _camera;
    final reference = widget.reference;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.angle),
        actions: [
          if (reference != null && shot == null)
            IconButton(
              tooltip: _overlay ? 'Скрыть прошлый снимок' : 'Показать прошлый снимок',
              onPressed: () => setState(() => _overlay = !_overlay),
              icon: Icon(_overlay ? Icons.layers : Icons.layers_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ColoredBox(
                color: Colors.black,
                child: Center(
                  child: shot != null
                      ? Image.memory(shot, fit: BoxFit.contain)
                      : camera != null
                      ? CameraPreview(
                          camera,
                          child: _overlay && reference != null
                              ? IgnorePointer(
                                  child: Opacity(
                                    opacity: .4,
                                    child: Image.memory(reference, fit: BoxFit.contain),
                                  ),
                                )
                              : null,
                        )
                      : _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Notice(_error!, danger: true),
                        )
                      : const CircularProgressIndicator(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (shot == null && reference != null && _overlay)
                    const Text('Совместите оборудование с контуром на снимке выдачи.'),
                  if (shot != null && _quality != null)
                    Notice(_quality!, icon: Icons.warning_amber_outlined),
                  if (shot == null)
                    FilledButton.icon(
                      onPressed: camera == null || _capturing ? null : _capture,
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Сделать снимок'),
                    )
                  else ...[
                    FilledButton(
                      onPressed: () => Navigator.pop(context, shot),
                      child: const Text('Использовать снимок'),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _shot = null),
                      child: const Text('Переснять'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> photoQualityWarning(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 256, targetHeight: 256);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final pixels = (await image.toByteData())!;
      final gray = List<double>.generate(image.width * image.height, (index) {
        final offset = index * 4;
        return .2126 * pixels.getUint8(offset) +
            .7152 * pixels.getUint8(offset + 1) +
            .0722 * pixels.getUint8(offset + 2);
      });
      final brightness = gray.reduce((sum, pixel) => sum + pixel) / gray.length;
      if (brightness < 45) return 'Кадр тёмный. Попробуйте добавить света.';
      if (brightness > 225) return 'Кадр пересвечен. Попробуйте изменить освещение.';
      double sharpness = 0;
      final width = image.width;
      for (var y = 1; y < image.height - 1; y++) {
        for (var x = 1; x < width - 1; x++) {
          final i = y * width + x;
          final edge = 4 * gray[i] - gray[i - 1] - gray[i + 1] - gray[i - width] - gray[i + width];
          sharpness += edge * edge;
        }
      }
      if (sharpness / ((width - 2) * (image.height - 2)) < 46) {
        return 'Кадр может быть размытым. Попробуйте навести фокус и переснять.';
      }
      return null;
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
