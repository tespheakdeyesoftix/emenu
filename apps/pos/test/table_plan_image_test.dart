import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/table_plan/table_plan_image.dart';
import 'package:emenu_pos/features/table_plan/table_plan_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/table_plan_fixture.dart';

Future<Uint8List> png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xffeeeedd),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('preparation rejects invalid files and optimizes without changing proportions', () async {
    for (final bytes in [
      Uint8List(0),
      Uint8List(floorPlanSourceBytes + 1),
      Uint8List.fromList([1, 2, 3, 4]),
    ]) {
      await expectLater(prepareFloorPlanImage(bytes), throwsFormatException);
    }
    await expectLater(
      prepareFloorPlanImage(await png(4097, 1)),
      throwsFormatException,
    );
    final result = await prepareFloorPlanImage(await png(3000, 1500));
    expect((result.width, result.height), (2400, 1200));
    expect(result.bytes.length, lessThanOrEqualTo(floorPlanUploadBytes));
    final codec = await ui.instantiateImageCodec(result.bytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 2400);
    frame.image.dispose();
    codec.dispose();
  });

  test('image uploads save references, reload privately, cache, replace and remove', () async {
    final api = MemoryTablePlanApi(),
        image = await prepareFloorPlanImage(await png(200, 100));
    final c = api.controller();
    await c.begin('main');
    await c.uploadImage(image);
    final reference = c.draft.value!.image!;
    expect(api.writes, isEmpty);
    expect(c.dirty, isTrue);
    expect(await c.imageData('main', reference), image.bytes);
    expect(api.imageReads, 0);
    expect(await c.save(), isTrue);
    expect(
      api.writes.single.body['table_layout_config']['canvas']['image'],
      reference.toJson(),
    );
    expect(api.writes.single.body.toString(), isNot(contains('iVBOR')));
    c.clearScope();
    await c.begin('main');
    expect(c.draft.value!.image!.id, reference.id);
    expect(await c.imageData('main', reference), image.bytes);
    expect(await c.imageData('main', reference), image.bytes);
    expect(api.imageReads, 1);
    final replacement = await prepareFloorPlanImage(await png(100, 200));
    await c.uploadImage(replacement);
    expect(c.draft.value!.image!.id, isNot(reference.id));
    c.discard();
    expect(c.draft.value!.image!.id, reference.id);
    c.setBackground(TablePlanBackground.wood);
    expect(c.draft.value!.image, isNull);
    c.discard();
    c.removeImage();
    expect(await c.save(), isTrue);
    expect(c.draft.value!.image, isNull);
  });

  test(
    'failed upload and late response cannot overwrite another scope',
    () async {
      final api = MemoryTablePlanApi(),
          image = await prepareFloorPlanImage(await png(100, 50));
      final c = api.controller();
      await c.begin('main');
      api.uploadError = const PosApiError(0, 'OFFLINE', 'Offline');
      await expectLater(c.uploadImage(image), throwsA(isA<PosApiError>()));
      expect(c.draft.value!.image, isNull);
      expect(c.uploadingImage.value, isFalse);
      api.uploadError = null;
      api.uploading = Completer();
      final upload = c.uploadImage(image);
      expect(c.canEdit, isFalse);
      expect(await c.save(), isFalse);
      c.clearScope();
      await c.begin('empty');
      api.uploading!.complete();
      await upload;
      expect(c.selected.value!.id, 'empty');
      expect(c.draft.value!.image, isNull);
      expect(c.uploadingImage.value, isFalse);
    },
  );

  test('image reference validates identity and dimensions', () {
    final reference = {'id': 'a' * 64, 'width': 1200, 'height': 800};
    final layout = planLayout().copyWith(
      image: TablePlanImage.fromJson(reference),
    );
    expect(TableLayout.fromJson(layout.toJson()).image!.toJson(), reference);
    for (final patch in [
      {'id': 'https://example.test/a.png'},
      {'width': 2401},
      {'height': 0},
      {'width': 1.5},
    ]) {
      expect(
        () => TablePlanImage.fromJson({...reference, ...patch}),
        throwsFormatException,
      );
    }
  });
}
