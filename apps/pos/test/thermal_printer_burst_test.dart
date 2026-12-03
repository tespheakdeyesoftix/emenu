import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/store_host.dart';
import 'package:emenu_pos/core/store_transport.dart';
import 'package:emenu_pos/features/printing/kitchen_dispatcher.dart';
import 'package:emenu_pos/features/printing/printer_mapping_store.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:uuid/uuid.dart';

import 'register_authority_test.dart' as fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  for (final transport in ['network', 'bluetooth']) {
    test(
      'two paired tills submit Food and Drink while a two-copy receipt uses the same $transport printer',
      () async {
        final overrides = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() => HttpOverrides.global = overrides);
        final packets = <List<int>>[];
        final started = Completer<void>();
        final release = Completer<void>();
        var active = 0;
        var peak = 0;
        Future<void> receive(Future<List<int>> incoming) async {
          active++;
          if (active > peak) peak = active;
          packets.add(await incoming);
          if (!started.isCompleted) started.complete();
          await release.future;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          active--;
        }

        var port = 9100;
        if (transport == 'network') {
          final server = await ServerSocket.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          port = server.port;
          addTearDown(server.close);
          server.listen((socket) async {
            await receive(
              socket.fold(
                <int>[],
                (List<int> all, chunk) => all..addAll(chunk),
              ),
            );
            await socket.close();
          });
        } else {
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
            call,
          ) async {
            expect(call.method, 'bluetoothPrint');
            final bytes = call.arguments['bytes'] as Uint8List;
            await receive(Future.value(bytes));
            return bytes.length;
          });
          addTearDown(
            () => messenger.setMockMethodCallHandler(
              WindowsReceiptPrinter.channel,
              null,
            ),
          );
        }
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await fixture.prepare(db);
        final snapshot = fixture.snapshot('morning');
        final groups = [
          for (final name in ['Food', 'Drink'])
            {'id': name, 'printer_name': name, 'printer_type': 'KOT Printer'},
        ];
        final products = [
          for (final group in groups)
            {
              ...fixture.coffee,
              'id': group['id'],
              'name': group['id'],
              'printers': [group],
              'allow_send_to_kitchen': true,
            },
        ];
        snapshot['catalog']['products'] = products;
        snapshot['context']['printers'] = groups;
        snapshot['tables'] = [
          for (final id in ['table', 'table2'])
            {'id': id, 'label': id, 'status': 'available'},
        ];
        await db.saveSnapshot(fixture.profileId, snapshot);
        final scope = PrinterMappingStore.scope(
          'https://pos.example.test',
          'store',
          fixture.profileId,
        );
        final dir = await Directory.systemTemp.createTemp('shared-kot-');
        addTearDown(() => dir.delete(recursive: true));
        final mappings = PrinterMappingStore(directory: () async => dir);
        ReceiptPrinterSettings device(String name) => ReceiptPrinterSettings(
          name: name,
          transport: transport,
          host: transport == 'network' ? '127.0.0.1' : '00:11:22:33:44:55',
          port: port,
        );
        for (final group in groups) {
          await mappings.save(scope, group['id']!, [device(group['id']!)]);
        }
        final worker = KitchenDispatcher(db, mappings: mappings);
        addTearDown(worker.close);
        final errors = <Object>[];
        await worker.start(errors.add);
        final authority = RegisterAuthority(db, now: () => fixture.overnight);
        final host = StoreHost(
          authority,
          StoreCertificate.generate(),
          verifyPosSession: (_) async => {
            'business': {'id': 'store'},
            'profile': {'id': fixture.profileId, 'branch_id': 'branch'},
            'operator': {'id': 'owner', 'name': 'Owner', 'role': 'owner'},
          },
        );
        await host.start(address: InternetAddress.loopbackIPv4, port: 0);
        addTearDown(host.close);
        final tills = <(StoreClient, String, String)>[];
        for (final table in ['table', 'table2']) {
          final invitation = host.invitation('127.0.0.1');
          final till = StoreClient(invitation.endpoint);
          addTearDown(till.close);
          final grant = await till.pair(
            invitation: invitation,
            attemptId: const Uuid().v4(),
            label: table,
            posToken: 'owner',
          );
          tills.add((till, grant['staff_credential'] as String, table));
        }
        await Future.wait([
          for (final (till, staff, table) in tills)
            till.command(
              id: 'submit_$table',
              staffCredential: staff,
              action: RegisterAction.hold,
              body: {
                ...fixture.order(),
                'table_id': table,
                'submit_order': true,
                'table_status': 'occupied',
                'total_minor': 220,
                'quote': [
                  for (final p in products) CartLine(p).quote(fixture.config),
                ],
              },
            ),
        ]);
        await started.future.timeout(const Duration(seconds: 10));
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder);
        final raster = RenderedReceipt(recorder.endRecording(), 64, 1, []);
        addTearDown(raster.dispose);
        final expected = encodeEscPos(
          await raster.bands(rows: 256).toList(),
          copies: 2,
        );
        final receipt = WindowsReceiptPrinter().send(
          device('Front counter'),
          raster,
          geometry: const PrinterGeometry(dpi: 203, widthDots: 64),
          paperMm: 80,
          copies: 2,
          title: 'Receipt',
        );
        release.complete();
        await receipt;
        await db
            .select(db.kitchenPrintJobs)
            .watch()
            .firstWhere((rows) => rows.isEmpty)
            .timeout(const Duration(seconds: 15));
        expect(errors, isEmpty);
        expect(peak, 1);
        expect(packets, hasLength(5));
        expect(
          packets.where((p) => p.length == expected.length).single,
          orderedEquals(expected),
        );
        final kot = packets.where((p) => p.length != expected.length);
        expect(kot.map(base64.encode).toSet(), hasLength(4));
        for (final packet in kot) {
          expect(packet.sublist(packet.length - 3), [0x1d, 0x56, 1]);
        }
      },
    );
  }
}
