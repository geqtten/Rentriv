import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

Future<void> exportFile(
  BuildContext context,
  Uint8List data,
  String name,
) async {
  final box = context.findRenderObject();
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(data, mimeType: 'application/pdf')],
      fileNameOverrides: [name],
      sharePositionOrigin: box is RenderBox ? box.localToGlobal(Offset.zero) & box.size : null,
    ),
  );
}
