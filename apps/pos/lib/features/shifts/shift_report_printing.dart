import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/pos_api.dart';
import '../../core/register_database.dart'
    show RegisterDatabase, RegisterInstallation;
import '../printing/printer_mapping_store.dart';
import '../printing/receipt_printer.dart';
import '../printing/receipt_renderer.dart';
import 'thermal_report_paper.dart';
import 'shift_report_ticket.dart';
import 'summary_report_settings.dart';

class ShiftReportPrinting {
  ShiftReportPrinting({ReceiptPrinter? printer, PrinterMappingStore? mappings})
    : printer = printer ?? WindowsReceiptPrinter(),
      mappings = mappings ?? PrinterMappingStore.instance;

  static final instance = ShiftReportPrinting();
  final ReceiptPrinter printer;
  final PrinterMappingStore mappings;

  Future<List<ReceiptPrinterSettings>> thermalPrinters(
    RegisterInstallation? installation,
    List<Json> directory,
  ) {
    if (installation == null) {
      throw const FormatException('printer_not_assigned');
    }
    return mappings.receiptTargets(
      PrinterMappingStore.scope(
        installation.apiOrigin,
        installation.businessId,
        installation.profileId,
      ),
      directory,
    );
  }

  Future<bool> printSystem(List<ThermalReportPage> pages, String title) =>
      ThermalReportPage.printPages(pages, title, systemPaper: true);

  Future<void> printAfterClose({
    required RegisterDatabase database,
    required RegisterInstallation installation,
    required String id,
    required bool day,
    required Json context,
    required bool manager,
    required Future<Json> Function({
      required bool includeBills,
      required bool includeProducts,
    })
    readReport,
  }) async {
    final reports = await database.reportSettings(installation.profileId);
    final settings = day ? reports.day : reports.shift;
    final types = ShiftReportType.values.where(
      settings.autoPrintReports.contains,
    );
    if (types.isEmpty) return;
    final devices = await thermalPrinters(
      installation,
      jsonRows(context['printers']),
    );
    final device = devices
        .where((p) => p.identity == settings.printerId)
        .firstOrNull;
    if (device == null) throw const FormatException('printer_not_assigned');
    if (device.transport == 'windows' &&
        printer is WindowsReceiptPrinter &&
        await WindowsReceiptPrinter.channel.invokeMethod<bool>(
              'silentReportPrinter',
              {'name': device.name},
            ) !=
            true) {
      throw const FormatException('report_select_physical_printer');
    }
    final data = await readReport(
      includeBills: types.any((type) => type.needsBills),
      includeProducts: types.contains(ShiftReportType.products),
    );
    final language = settings.printLanguage.resolved;
    final material = await language.loadMaterialLocalizations();
    final generatedAt = DateTime.now().toUtc();
    final reference = shiftReportReference(id, data['document_number']);
    final period = language.translate(
      day ? 'report_working_day_title' : 'report_shift_title',
    );
    (Object, StackTrace)? firstFailure;
    for (final type in types) {
      try {
        if (!type.hasPrintData(data)) {
          throw const FormatException('SHIFT_DETAILS_UNAVAILABLE');
        }
        final lines = shiftReportLines(
          material,
          data,
          jsonObject(context['business']),
          type,
          day: day,
          manager: manager,
          generatedAt: generatedAt,
          settings: settings,
          use24:
              WidgetsBinding.instance.platformDispatcher.alwaysUse24HourFormat,
          register: context['profile']?['name']?.toString(),
          branch: context['profile']?['branch_name']?.toString(),
          dateFormat: formatShiftReportDate,
          translate: language.translate,
        );
        final sent = await printThermal(
          ThermalReportPage.paginate(lines),
          '$period · ${language.translate(type.label)} · $reference',
          device,
        );
        if (!sent) throw const FormatException('PRINT_FAILED');
      } catch (error, stack) {
        firstFailure ??= (error, stack);
      }
    }
    if (firstFailure != null) {
      Error.throwWithStackTrace(firstFailure.$1, firstFailure.$2);
    }
  }

  Future<bool> printThermal(
    List<ThermalReportPage> pages,
    String title,
    ReceiptPrinterSettings device,
  ) async {
    final target = await TicketPrintTarget.open(printer, device, 80);
    target.geometry.validate();
    final page = ThermalReportPage.roll(pages);
    try {
      await target.printPage((geometry) async {
        final scale =
            (geometry.widthDots - geometry.leftMarginDots) /
            ThermalReportPage.paperWidth;
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)
          ..translate(geometry.leftMarginDots.toDouble(), 0)
          ..scale(scale);
        page.paint(canvas, ui.Size(ThermalReportPage.paperWidth, page.height));
        return RenderedReceipt(
          recorder.endRecording(),
          geometry.widthDots,
          (page.height * scale).ceil(),
          const [],
          singleRoll: true,
        );
      }, title: title);
    } on PlatformException catch (error) {
      if (error.message == 'REPORT_ROLL_TOO_LONG') {
        throw const FormatException('report_driver_roll_limit');
      }
      rethrow;
    }
    return true;
  }
}
