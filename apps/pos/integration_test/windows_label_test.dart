import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/templates/label_sticker.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const name = String.fromEnvironment('TEST_LABEL_PRINTER');
  const width = int.fromEnvironment('TEST_LABEL_WIDTH', defaultValue: 30);
  const height = int.fromEnvironment('TEST_LABEL_HEIGHT', defaultValue: 20);
  testWidgets('spools one sample sticker using the Windows label driver', (
    _,
  ) async {
    final printer = WindowsReceiptPrinter();
    const device = ReceiptPrinterSettings(
      name: name,
      escPos: true,
      labelHeightMm: height,
    );
    expect(device.raw, isFalse);
    expect(await printer.printers(), contains(name));
    final geometry = await printer.geometry(device, width);
    final label = LabelSticker({
      'width': width,
      'height': height,
      'language': 'km',
      'font_size_pt': 8,
      'code': true,
      'margin_top_mm': 0,
      'margin_bottom_mm': 0,
      'margin_left_mm': 0.5,
      'margin_right_mm': 0,
    });
    final page = label.pages([
      label.item(
        const CartLine(
          {'code': 'C01', 'name_km': 'កាហ្វេទឹកកក'},
          quantity: 2,
          note: 'ORDER TEST',
        ),
      ),
    ]).first;
    final raster = await label.render(page, 'order123', geometry);
    try {
      await printer.send(
        device,
        raster,
        paperMm: width,
        geometry: geometry,
        copies: 1,
        title: 'POS LABEL TEST',
      );
    } finally {
      raster.dispose();
    }
  }, skip: name.isEmpty);
}
