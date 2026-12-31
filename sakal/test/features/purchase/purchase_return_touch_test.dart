import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/features/purchase/data/models/purchase_return_model.dart';
import 'package:sakal/features/purchase/domain/repositories/purchase_return_repository.dart';
import 'package:sakal/features/purchase/presentation/providers/purchase_return_providers.dart';
import 'package:sakal/features/purchase/presentation/screens/purchase_return_entry_screen.dart';
import 'package:sakal/features/purchase/presentation/screens/purchase_return_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements PurchaseReturnRepository {}

class _FakeMap extends Fake implements Map<String, dynamic> {}

class _FakeMapList extends Fake implements List<Map<String, dynamic>> {}

void _phone(WidgetTester t, [Size size = const Size(390, 844)]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

const _grn = {
  'grn_no': 'GRN-001',
  'grn_date': '2026-06-30',
  'grn_currency_id': 'ccy-usd',
  'currency': {'currency_id': 'USD'},
  'rate_to_base': 1,
  'rate_to_local': 2800,
  'billed_invoice_no': 'PINV-001',
};

Map<String, dynamic> _grnLine({String tracking = 'NONE', String? po}) => {
      'serial_no': 1,
      'product_id': 'prod-001',
      'product': {'product_code': 'SP', 'product_name': 'Soap', 'tracking_type': tracking},
      'uom_id': 'pc',
      'uom': {'description': 'Piece'},
      'uom_conversion_factor': 1,
      'base_qty': 10,
      'rate': 25,
      'final_amount': 290,
      'tax_group_id': 'tg-1',
      'tax_amount': 40,
      'barcode': null,
      'source_po_order_no': po,
    };

void main() {
  late _MockRepo repo;

  setUpAll(() {
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeMapList());
  });

  void stubLines(Map<String, dynamic> line) {
    when(() => repo.getGrnLines(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        grnNo: any(named: 'grnNo'),
        grnDate: any(named: 'grnDate'))).thenAnswer((_) async => [line]);
  }

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getUsers(clientId: any(named: 'clientId'), companyId: any(named: 'companyId')))
        .thenAnswer((_) async => []);
    when(() => repo.getSuppliersWithApprovedGrns(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'sup-001', 'account_code': 'SUP01', 'account_name': 'Supplier One'},
            ]);
    when(() => repo.getCommonMastersByType(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId'), typeKey: any(named: 'typeKey')))
        .thenAnswer((_) async => [
              {'description': 'Damaged goods'},
            ]);
    when(() => repo.getGrnsForSupplier(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        supplierId: any(named: 'supplierId'))).thenAnswer((_) async => [_grn]);
    when(() => repo.getFullyReturnedGrnKeys(clientId: any(named: 'clientId'), companyId: any(named: 'companyId')))
        .thenAnswer((_) async => <String>{});
    stubLines(_grnLine());
    when(() => repo.getGrnCharges(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        grnNo: any(named: 'grnNo'),
        grnDate: any(named: 'grnDate'))).thenAnswer((_) async => []);
    when(() => repo.getAlreadyReturnedQtyByGrnLine(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        grnNo: any(named: 'grnNo'),
        grnDate: any(named: 'grnDate'))).thenAnswer((_) async => {1: 2.0});
    when(() => repo.getGrnLineBatches(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            grnNo: any(named: 'grnNo'),
            grnDate: any(named: 'grnDate'),
            lineSerial: any(named: 'lineSerial')))
        .thenAnswer((_) async => [
              {'batch_no': 'B1', 'base_qty': 10},
            ]);
    when(() => repo.getBatchBalance(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: any(named: 'locationId'),
        productId: any(named: 'productId'),
        batchNo: any(named: 'batchNo'))).thenAnswer((_) async => 3);
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        charges: any(named: 'charges'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'PRET-010');
    when(() => repo.cacheReturnLocally(
        effectiveReturnNo: any(named: 'effectiveReturnNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        charges: any(named: 'charges'))).thenAnswer((_) async {});
    when(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        returnNo: any(named: 'returnNo'),
        returnDate: any(named: 'returnDate'),
        reopenPo: any(named: 'reopenPo'),
        approvedBy: any(named: 'approvedBy'))).thenAnswer((_) async {});
    when(() => repo.getPostedVouchers(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        returnNo: any(named: 'returnNo'))).thenAnswer((_) async => []);
  });

  List<Override> overrides({bool approve = false, bool edit = true}) => [
        purchaseReturnRepositoryProvider.overrideWithValue(repo),
        syncEngineProvider.overrideWithValue(SyncEngine(null)),
        currenciesProvider.overrideWith((ref) async => [
              {'id': 'ccy-usd', 'currency_id': 'USD', 'currency_name': 'US Dollar', 'rate_decimal_places': 2},
            ]),
        baseCurrencyProvider.overrideWith((ref) async => 'USD'),
        localCurrencyProvider.overrideWith((ref) async => 'FC'),
        if (approve)
          menuProvider.overrideWith((_) => [
                MenuModule(moduleCode: 'PR', moduleName: 'Purchase', serialNo: 1, groups: [
                  MenuGroup(groupCode: 'T', groupName: 'Transactions', serialNo: 1, features: [
                    MenuFeature.fromJson({
                      'feature_code': 'PR-RET',
                      'feature_name': 'Purchase Return',
                      'screen_name': RouteNames.purchaseReturns,
                      'add_allowed': edit,
                      'edit_allowed': edit,
                      'approve_allowed': true,
                    }),
                  ]),
                ]),
              ]),
      ];

  void stubDraft() {
    when(() => repo.getHeader(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        returnNo: any(named: 'returnNo'),
        returnDate: any(named: 'returnDate'))).thenAnswer((_) async => const PurchaseReturnModel(
          id: 'ret-1',
          clientId: 'client-001',
          companyId: 'company-001',
          locationId: 'loc-001',
          returnNo: 'PRET-001',
          returnDate: '2026-07-10',
          supplierId: 'sup-001',
          supplierCode: 'SUP01',
          supplierName: 'Supplier One',
          returnCurrencyId: 'ccy-usd',
          returnCurrencyCode: 'USD',
          rateToBase: 1,
          rateToLocal: 2800,
          taxableAmount: 200,
          taxAmount: 32,
          returnTotal: 232,
          reason: 'Damaged goods',
          status: 'DRAFT',
        ));
    when(() => repo.getReturnLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            returnNo: any(named: 'returnNo'),
            returnDate: any(named: 'returnDate')))
        .thenAnswer((_) async => [
              {
                'source_grn_no': 'GRN-001',
                'source_grn_date': '2026-06-30',
                'source_grn_line_serial': 1,
                'product_id': 'prod-001',
                'serial_no': 1,
                'qty_pack': 8,
                'qty_loose': 0,
                'base_qty': 8,
              },
            ]);
    when(() => repo.getReturnCharges(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        returnNo: any(named: 'returnNo'),
        returnDate: any(named: 'returnDate'))).thenAnswer((_) async => []);
  }

  Future<void> reveal(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
  }

  Future<void> pickSupplier(WidgetTester t) async {
    await t.tap(find.byKey(const Key('return_supplier')));
    await t.pumpAndSettle();
    await t.tap(find.text('[SUP01] Supplier One').last);
    await t.pumpAndSettle();
  }

  Finder field(String key) =>
      find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextFormField));

  testWidgets('phone return: ticked receipt fills what is left, a lower quantity saves', (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const PurchaseReturnEntryScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    await pickSupplier(t);
    await t.tap(find.byKey(const ValueKey('return_grn_GRN-001')));
    await t.pumpAndSettle();
    // 10 received, 2 already returned earlier.
    await reveal(t, find.byKey(const ValueKey('return_pack_GRN-001_1')));
    expect(t.widget<TextFormField>(field('return_pack_GRN-001_1')).controller!.text, '8.00');

    await t.enterText(find.byKey(const ValueKey('return_pack_GRN-001_1')), '4');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_return')));
    await t.pumpAndSettle();

    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        lines: captureAny(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        charges: any(named: 'charges'),
        userId: any(named: 'userId'))).captured;
    final header = captured[0] as Map<String, dynamic>;
    final lines = captured[1] as List<Map<String, dynamic>>;
    expect(header['supplier_id'], 'sup-001');
    expect(header['return_currency_id'], 'ccy-usd');
    expect(header['rate_to_local'], 2800.0);
    expect(header['taxable_amount'], 100.0); // 4 × 25
    expect(header['tax_amount'], 16.0); // billed: 40 × 4/10
    expect(lines.single['base_qty'], 4.0);
    expect(lines.single['rate'], 25.0);
    expect(lines.single['source_grn_no'], 'GRN-001');
  });

  testWidgets('phone refuses returning more of a batch than is in stock', (t) async {
    _phone(t);
    stubLines(_grnLine(tracking: 'BATCH'));
    await pumpApp(t, const PurchaseReturnEntryScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await pickSupplier(t);
    await t.tap(find.byKey(const ValueKey('return_grn_GRN-001')));
    await t.pumpAndSettle();

    await reveal(t, find.byKey(const ValueKey('return_batch_GRN-001_1_B1')));
    expect(find.textContaining('in stock 3'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('return_batch_GRN-001_1_B1')), '8');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_return')));
    await t.pumpAndSettle();

    expect(find.text('Check purchase return'), findsOneWidget);
    expect(find.textContaining('Only 3.00 of batch B1'), findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        charges: any(named: 'charges'),
        userId: any(named: 'userId')));
  });

  testWidgets('unticking a receipt while its lines load leaves no lines behind', (t) async {
    _phone(t);
    final lines = Completer<List<Map<String, dynamic>>>();
    when(() => repo.getGrnLines(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        grnNo: any(named: 'grnNo'),
        grnDate: any(named: 'grnDate'))).thenAnswer((_) => lines.future);
    await pumpApp(t, const PurchaseReturnEntryScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await pickSupplier(t);

    await t.tap(find.byKey(const ValueKey('return_grn_GRN-001')));
    await t.pump();
    // A second tap while loading is ignored rather than adding the lines twice.
    await t.tap(find.byKey(const ValueKey('return_grn_GRN-001')), warnIfMissed: false);
    await t.pump();
    lines.complete([_grnLine()]);
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('return_pack_GRN-001_1')), findsOneWidget);
    expect(find.text('Items · 1'), findsOneWidget);
  });

  testWidgets('phone approval asks about the order, saves first, then approves', (t) async {
    _phone(t);
    stubDraft();
    stubLines(_grnLine(po: 'PO-001'));
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        charges: any(named: 'charges'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'PRET-001');
    await pumpApp(t, const PurchaseReturnEntryScreen(editReturnNo: 'PRET-001', editReturnDate: '2026-07-10'),
        overrides: overrides(approve: true), session: testSession());
    await t.pumpAndSettle();

    await reveal(t, find.byKey(const ValueKey('return_pack_GRN-001_1')));
    await t.enterText(find.byKey(const ValueKey('return_pack_GRN-001_1')), '5');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('approve_return')));
    await t.pumpAndSettle();
    await t.tap(find.text('Approve return'));
    await t.pumpAndSettle();
    expect(find.text('Reopen the purchase order?'), findsOneWidget);
    await t.tap(find.byKey(const Key('return_reopen_po')));
    await t.pumpAndSettle();

    final saved = verify(() => repo.save(
        header: any(named: 'header'),
        lines: captureAny(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        charges: any(named: 'charges'),
        userId: any(named: 'userId'))).captured.single as List<Map<String, dynamic>>;
    expect(saved.single['base_qty'], 5.0);
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        returnNo: 'PRET-001',
        returnDate: '2026-07-10',
        reopenPo: true,
        approvedBy: any(named: 'approvedBy'))).called(1);
  });

  testWidgets('a user who may approve but not edit approves the saved return', (t) async {
    _phone(t);
    stubDraft();
    await pumpApp(t, const PurchaseReturnEntryScreen(editReturnNo: 'PRET-001', editReturnDate: '2026-07-10'),
        overrides: overrides(approve: true, edit: false), session: testSession());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('save_return')), findsNothing);
    await t.tap(find.byKey(const Key('approve_return')));
    await t.pumpAndSettle();
    await t.tap(find.text('Approve return'));
    await t.pumpAndSettle();

    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        charges: any(named: 'charges'),
        userId: any(named: 'userId')));
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        returnNo: 'PRET-001',
        returnDate: '2026-07-10',
        reopenPo: false,
        approvedBy: any(named: 'approvedBy'))).called(1);
  });

  testWidgets('phone list shows return cards and the new return button', (t) async {
    _phone(t);
    when(() => repo.listPurchaseReturns(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            search: any(named: 'search'),
            status: any(named: 'status'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset')))
        .thenAnswer((_) async => [
              PurchaseReturnModel.fromJson(const {
                'id': 'ret-1',
                'client_id': 'client-001',
                'company_id': 'company-001',
                'location_id': 'loc-001',
                'return_no': 'PRET-001',
                'return_date': '2026-07-10',
                'supplier_id': 'sup-001',
                'supplier': {'account_code': 'SUP01', 'account_name': 'Supplier One'},
                'return_currency_id': 'ccy-usd',
                'currency': {'currency_id': 'USD'},
                'return_total': 232,
                'reason': 'Damaged goods',
                'status': 'DRAFT',
              }),
            ]);
    await pumpApp(t, const PurchaseReturnListScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('return_search')), findsOneWidget);
    expect(find.byKey(const Key('new_return')), findsOneWidget);
    expect(find.text('Supplier One'), findsOneWidget);
    expect(find.text('Damaged goods'), findsOneWidget);
    expect(find.text('1 return loaded'), findsOneWidget);
  });
}
