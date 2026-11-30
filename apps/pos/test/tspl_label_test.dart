import 'dart:convert';
import 'dart:typed_data';

import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (widthMm, heightMm) in [(30, 20), (37, 23), (50, 40)]) {
    test(
      'TSPL positions each band on the selected $widthMm × $heightMm label',
      () {
        // The final byte has an unused bit on these printer rasters. Keep it white.
        final width = widthMm * 8 - 1;
        final height = heightMm * 8;
        final stride = (width + 7) ~/ 8;
        ReceiptRasterBand band(int top, int rows, int blackX) {
          final rgba = Uint8List(width * rows * 4)
            ..fillRange(0, width * rows * 4, 255);
          final pixel = 4 * blackX;
          rgba.fillRange(pixel, pixel + 3, 0);
          return ReceiptRasterBand(top, width, rows, rgba);
        }

        final data = encodeTsplLabel(
          [band(0, 2, 0), band(2, height - 2, width - 1)],
          widthMm: widthMm,
          heightMm: heightMm,
          copies: 2,
        );
        // Latin-1 keeps a one-to-one correspondence between bytes and indices.
        final stream = latin1.decode(data);
        final first = 'BITMAP 0,${height - 2},$stride,2,0,';
        final firstHeader = stream.indexOf(first);
        expect(firstHeader, greaterThan(0));
        final setup = stream.substring(0, firstHeader).split('\r\n');
        expect(
          setup,
          containsAllInOrder([
            'SIZE $widthMm mm,$heightMm mm',
            'DIRECTION 1',
            'REFERENCE 0,0',
            'CLS',
          ]),
        );

        final firstPixel = firstHeader + first.length;
        final firstPayload = data.sublist(firstPixel, firstPixel + stride * 2);
        expect(firstPayload.take(firstPayload.length - 1), everyElement(0xff));
        expect(firstPayload.last, 0xfd);

        final second = 'BITMAP 0,0,$stride,${height - 2},0,';
        final secondHeader = firstPixel + stride * 2 + 2;
        expect(
          stream.substring(firstPixel + stride * 2),
          startsWith('\r\n$second'),
        );
        final secondPixel = secondHeader + second.length;
        final secondPayload = data.sublist(
          secondPixel,
          secondPixel + stride * (height - 2),
        );
        final lastRow = secondPayload.length - stride;
        expect(secondPayload.take(lastRow), everyElement(0xff));
        expect(secondPayload[lastRow], 0x7f);
        expect(secondPayload.skip(lastRow + 1), everyElement(0xff));
        expect(
          stream.substring(secondPixel + secondPayload.length).trim(),
          'PRINT 1,2',
        );
      },
    );
  }
}
