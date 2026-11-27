import 'dart:typed_data';
import 'dart:ui' as ui;

/// Encode the first frame as a PNG, preserving transparency and aspect ratio.
Future<Uint8List> resizeToPng(String path, {required int maxEdge}) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final landscape = descriptor.width >= descriptor.height;
    codec = await descriptor.instantiateCodec(
      targetWidth: landscape && descriptor.width > maxEdge ? maxEdge : null,
      targetHeight: !landscape && descriptor.height > maxEdge ? maxEdge : null,
    );
    image = (await codec.getNextFrame()).image;
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
