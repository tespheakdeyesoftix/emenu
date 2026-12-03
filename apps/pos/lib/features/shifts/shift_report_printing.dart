import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';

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
    required Future<Json> Function() readSummary,
  }) async {
    final reports = await database.reportSettings(installation.profileId);
    final settings = day ? reports.day : reports.shift;
    if (!settings.autoPrint) return;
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
    final data = await readSummary();
    final locale = Get.locale ?? const Locale('en');
    final material = await GlobalMaterialLocalizations.delegate.load(locale);
    final lines = shiftReportLines(
      material,
      data,
      jsonObject(context['business']),
      ShiftReportType.sales,
      day: day,
      manager: manager,
      generatedAt: DateTime.now().toUtc(),
      settings: settings,
      use24: WidgetsBinding.instance.platformDispatcher.alwaysUse24HourFormat,
      register: context['profile']?['name']?.toString(),
      branch: context['profile']?['branch_name']?.toString(),
    );
    final reference = shiftReportReference(id, data['document_number']);
    final title =
        '${(day ? 'report_working_day_title' : 'report_shift_title').tr} $reference';
    await printThermal(ThermalReportPage.paginate(lines), title, device);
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
