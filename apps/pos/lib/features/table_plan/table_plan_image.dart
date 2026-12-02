import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:math' as math;

const floorPlanSourceBytes = 8 * 1024 * 1024;
const floorPlanUploadBytes = 2 * 1024 * 1024;
const floorPlanImageEdge = 2400;

class PreparedFloorPlanImage {
  const PreparedFloorPlanImage(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width, height;
}

Future<PreparedFloorPlanImage> prepareFloorPlanImage(Uint8List bytes) async {
  if (bytes.isEmpty || bytes.length > floorPlanSourceBytes) {
    throw const FormatException('table_plan_image_size_error');
  }
  final png =
      bytes.length >= 8 &&
      bytes[0] == 137 &&
      bytes[1] == 80 &&
      bytes[2] == 78 &&
      bytes[3] == 71;
  final jpeg =
      bytes.length >= 3 &&
      bytes[0] == 255 &&
      bytes[1] == 216 &&
      bytes[2] == 255;
  final webp =
      bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
  if (!png && !jpeg && !webp) {
    throw const FormatException('table_plan_image_type_error');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (descriptor.width > 4096 || descriptor.height > 4096) {
      throw const FormatException('table_plan_image_dimensions_error');
    }
    var scale = math.min(
      1.0,
      floorPlanImageEdge / math.max(descriptor.width, descriptor.height),
    );
    while (true) {
      final width = math.max(1, (descriptor.width * scale).round());
      final height = math.max(1, (descriptor.height * scale).round());
      final codec = await descriptor.instantiateCodec(
        targetWidth: width,
        targetHeight: height,
      );
      try {
        if (codec.frameCount != 1) {
          throw const FormatException('table_plan_image_type_error');
        }
        final frame = await codec.getNextFrame();
        try {
          final data = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (data != null && data.lengthInBytes <= floorPlanUploadBytes) {
            return PreparedFloorPlanImage(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
              width,
              height,
            );
          }
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
      if (math.max(width, height) <= 600) {
        throw const FormatException('table_plan_image_size_error');
      }
      scale *= .75;
    }
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('table_plan_image_type_error');
  } finally {
    descriptor?.dispose();
    buffer.dispose();
  }
}
