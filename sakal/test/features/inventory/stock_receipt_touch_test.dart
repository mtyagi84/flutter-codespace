import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/features/inventory/data/models/stock_receipt_model.dart';
import 'package:sakal/features/inventory/domain/repositories/stock_receipt_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/stock_receipt_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_receipt_entry_screen.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_receipt_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements StockReceiptRepository {}

class _FakeMap extends Fake implements Map<String, dynamic> {}

class _FakeMapList extends Fake implements List<Map<String, dynamic>> {}

void _phone(WidgetTester t, [Size size = const Size(390, 844)]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  late _MockRepo repo;

  setUpAll(() {
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeMapList());
  });

  final transfer = {
    'transfer_no': 'ST-009',
    'transfer_date': '2026-07-01',
    'from_location': {'location_name': 'Main Warehouse'},
    'to_location': {'location_name': 'Branch Store'},
  };

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getUsersForAutocomplete(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getReceivableTransfers(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [transfer]);
    when(() =>
        repo.getTransferLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            transferNo: any(named: 'transferNo'),
            transferDate: any(named: 'transferDate'))).thenAnswer((_) async => [
          {
            'serial_no': 1,
            'product_id': 'prod-001',
            'product': {
              'product_code': 'BOX',
              'product_name': 'Soap carton',
              'tracking_type': 'NONE'
            },
            'uom_id': 'uom-ctn',
            'uom': {'description': 'Carton'},
            'uom_conversion_factor': 12,
            'base_qty': 30,
            'barcode': '600100',
          },
        ]);
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'SRC-010');
    when(() => repo.cacheReceiptLocally(
        effectiveReceiptNo: any(named: 'effectiveReceiptNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool approve = false}) => [
        stockReceiptRepositoryProvider.overrideWithValue(repo),
        syncEngineProvider.overrideWithValue(SyncEngine(null)),
        if (approve)
          menuProvider.overrideWith((_) => [
                MenuModule(
                    moduleCode: 'IN',
                    moduleName: 'Inventory',
                    serialNo: 1,
                    groups: [
                      MenuGroup(
                          groupCode: 'T',
                          groupName: 'Transactions',
                          serialNo: 1,
                          features: [
                            MenuFeature.fromJson({
                              'feature_code': 'IN-SRC',
                              'feature_name': 'Stock Receipt',
                              'screen_name': RouteNames.stockReceipts,
                              'add_allowed': true,
                              'edit_allowed': true,
                              'approve_allowed': true,
                            }),
                          ]),
                    ]),
              ]),
      ];

  testWidgets(
      'phone receipt splits dispatched base units into packs and records a shortfall',
      (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const StockReceiptEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    expect(find.text('Receipt date'), findsOneWidget);
    await t.tap(find.byKey(const Key('receipt_transfer')));
    await t.pumpAndSettle();
    expect(find.text('Choose transfer'), findsWidgets);
    await t.tap(find.text('ST-009'));
    await t.pumpAndSettle();

    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Branch Store'), findsOneWidget);
    expect(find.text('Dispatched · 30 base units'), findsOneWidget);
    // 30 base units at 12 per carton = 2 cartons + 6 loose — never 30 cartons.
    expect(find.text('2.00'), findsOneWidget);
    expect(find.text('6.00'), findsOneWidget);
    expect(find.textContaining('will be written off'), findsNothing);

    await t.enterText(find.byKey(const ValueKey('receipt_loose_1')), '0');
    await t.pumpAndSettle();
    expect(
        find.text('Short · 6 base units will be written off'), findsOneWidget);
    expect(find.text('1 short'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_receipt')));
    await t.pumpAndSettle();
    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        lines: captureAny(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).captured;
    final header = captured[0] as Map<String, dynamic>;
    final lines = captured[1] as List<Map<String, dynamic>>;
    expect(header['source_transfer_no'], 'ST-009');
    expect(lines.single['received_qty_pack'], 2.0);
    expect(lines.single['received_qty_loose'], 0.0);
    expect(lines.single['received_base_qty'], 24.0);
    expect(lines.single['barcode'], '600100');
  });

  testWidgets('phone blocks receiving more than was dispatched', (t) async {
    _phone(t);
    await pumpApp(t, const StockReceiptEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('receipt_transfer')));
    await t.pumpAndSettle();
    await t.tap(find.text('ST-009'));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const ValueKey('receipt_pack_1')), '3');
    await t.pumpAndSettle();
    expect(find.textContaining('cannot exceed the dispatched qty'),
        findsOneWidget);
    await t.tap(find.byKey(const Key('save_receipt')));
    await t.pumpAndSettle();
    expect(find.text('Check stock receipt'), findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId')));
  });

  testWidgets(
      'phone approval confirms the saved receipt and blocks unsaved edits',
      (t) async {
    _phone(t, const Size(320, 640));
    when(() =>
        repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            receiptNo: any(named: 'receiptNo'),
            receiptDate: any(named: 'receiptDate'))).thenAnswer((_) async => {
          'receipt_no': 'SRC-001',
          'receipt_date': '2026-07-05',
          'status': 'DRAFT',
          'source_transfer_no': 'ST-009',
          'source_transfer_date': '2026-07-01',
          'from_location': {'location_name': 'Main Warehouse'},
          'to_location': {'location_name': 'Branch Store'},
          'remarks': '',
        });
    when(() =>
        repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            receiptNo: any(named: 'receiptNo'),
            receiptDate: any(named: 'receiptDate'))).thenAnswer((_) async => [
          {
            'serial_no': 1,
            'source_transfer_line_serial': 1,
            'product_id': 'prod-001',
            'product': {
              'product_code': 'BOX',
              'product_name': 'Soap carton',
              'tracking_type': 'NONE'
            },
            'uom_id': 'uom-ctn',
            'uom': {'description': 'Carton'},
            'uom_conversion_factor': 12,
            'received_qty_pack': 2,
            'received_qty_loose': 6,
            'remarks': '',
          },
        ]);
    await pumpApp(
        t,
        const StockReceiptEntryScreen(
            editReceiptNo: 'SRC-001', editReceiptDate: '2026-07-05'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('approve_receipt')));
    await t.pumpAndSettle();
    expect(find.text('Approve receipt'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const ValueKey('receipt_loose_1')), '1');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('approve_receipt')));
    await t.pumpAndSettle();
    expect(find.text('Save your changes before approving this receipt.'),
        findsOneWidget);
    expect(find.text('Approve receipt'), findsNothing);
    verifyNever(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        receiptNo: any(named: 'receiptNo'),
        receiptDate: any(named: 'receiptDate'),
        approvedBy: any(named: 'approvedBy')));
  });

  testWidgets('phone list shows receipt cards with route and status',
      (t) async {
    _phone(t);
    when(() =>
        repo.listReceipts(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status'))).thenAnswer((_) async => [
          StockReceiptHeader.fromJson({
            'receipt_no': 'SRC-001',
            'receipt_date': '2026-07-05',
            'status': 'DRAFT',
            'source_transfer_no': 'ST-009',
            'from_location': {'location_name': 'Main Warehouse'},
            'to_location': {'location_name': 'Branch Store'},
          }),
        ]);
    await pumpApp(t, const StockReceiptListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('SRC-001'), findsOneWidget);
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Branch Store'), findsOneWidget);
    expect(find.text('From ST-009'), findsOneWidget);
    expect(find.text('1 receipt loaded'), findsOneWidget);

    await t.enterText(find.byKey(const Key('receipt_search')), 'ST-009');
    await t.pumpAndSettle();
    expect(find.text('SRC-001'), findsOneWidget);
    await t.enterText(find.byKey(const Key('receipt_search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No matching receipts'), findsOneWidget);
  });

  Future<void> pickTransfer(WidgetTester t) async {
    await t.tap(find.byKey(const Key('receipt_transfer')));
    await t.pumpAndSettle();
    await t.tap(find.text('ST-009'));
    await t.pumpAndSettle();
  }

  // Review 2026-12-31, finding 01.
  testWidgets(
      'pack-only receipt of 13 units at 12 per carton saves 13, not 12.96',
      (t) async {
    _phone(t);
    when(() => repo.getTransferLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            transferNo: any(named: 'transferNo'),
            transferDate: any(named: 'transferDate')))
        .thenAnswer((_) async => [
              {
                'serial_no': 1,
                'product_id': 'prod-001',
                'product': {'product_code': 'BOX', 'product_name': 'Soap carton', 'tracking_type': 'NONE'},
                'uom_id': 'uom-ctn',
                'uom': {'description': 'Carton'},
                'uom_conversion_factor': 12,
                'base_qty': 13,
              },
            ]);
    await pumpApp(t, const StockReceiptEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(qtyEntryMode: 'PACK_ONLY'));
    await t.pumpAndSettle();
    await pickTransfer(t);
    expect(find.text('1.08'), findsOneWidget);
    expect(find.textContaining('will be written off'), findsNothing);

    await t.tap(find.byKey(const Key('save_receipt')));
    await t.pumpAndSettle();
    final line = (verify(() => repo.save(
            header: any(named: 'header'),
            lines: captureAny(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            userId: any(named: 'userId'))).captured.single as List).single;
    expect(line['received_base_qty'], 13.0);
  });

  // Review 2026-12-31, finding 04.
  testWidgets('a comma in the pack field is refused, never read as zero',
      (t) async {
    _phone(t);
    await pumpApp(t, const StockReceiptEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await pickTransfer(t);
    await t.enterText(find.byKey(const ValueKey('receipt_pack_1')), '2,5');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_receipt')));
    await t.pumpAndSettle();
    expect(find.textContaining('"2,5", which is not a number'), findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId')));
  });

  // Review 2026-12-31, finding 05.
  testWidgets('the source barcode shows only when barcodes are in use',
      (t) async {
    _phone(t);
    await pumpApp(t, const StockReceiptEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await pickTransfer(t);
    expect(find.textContaining('600100'), findsNothing);
    await t.tap(find.byKey(const Key('save_receipt')));
    await t.pumpAndSettle();
    final line = (verify(() => repo.save(
            header: any(named: 'header'),
            lines: captureAny(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            userId: any(named: 'userId'))).captured.single as List).single;
    // Still saved for traceability.
    expect(line['barcode'], '600100');
  });
}
