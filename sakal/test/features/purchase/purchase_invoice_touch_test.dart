import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/purchase/data/models/purchase_invoice_model.dart';
import 'package:sakal/features/purchase/domain/repositories/purchase_invoice_repository.dart';
import 'package:sakal/features/purchase/presentation/providers/purchase_invoice_providers.dart';
import 'package:sakal/features/purchase/presentation/screens/purchase_invoice_entry_screen.dart';
import 'package:sakal/features/purchase/presentation/screens/purchase_invoice_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements PurchaseInvoiceRepository {}

class _FakeMap extends Fake implements Map<String, dynamic> {}

class _FakeRefs extends Fake implements List<Map<String, String>> {}

void _phone(WidgetTester t, [Size size = const Size(390, 844)]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Map<String, dynamic> _grn(String no) => {
      'grn_no': no,
      'grn_date': '2026-06-30',
      'grn_currency_id': 'ccy-usd',
      'currency': {'currency_id': 'USD'},
      'rate_to_base': 1,
      'rate_to_local': 2800,
    };

void main() {
  late _MockRepo repo;

  setUpAll(() {
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeRefs());
  });

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getUsers(clientId: any(named: 'clientId'), companyId: any(named: 'companyId')))
        .thenAnswer((_) async => []);
    when(() => repo.getSuppliersWithPendingGrns(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'sup-001', 'account_code': 'SUP01', 'account_name': 'Supplier One'},
            ]);
    when(() => repo.getPendingGrnsForSupplier(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            supplierId: any(named: 'supplierId'),
            excludeInvoiceNo: any(named: 'excludeInvoiceNo')))
        .thenAnswer((_) async => [_grn('GRN-001'), _grn('GRN-002')]);
    when(() => repo.getGrnBillingDefaults(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            grnRefs: any(named: 'grnRefs')))
        .thenAnswer((_) async => {'taxable_amount': 1000.0, 'tax_amount': 160.0});
    when(() => repo.save(
        header: any(named: 'header'),
        grnRefs: any(named: 'grnRefs'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'PINV-010');
    when(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: any(named: 'invoiceNo'),
        invoiceDate: any(named: 'invoiceDate'),
        approvedBy: any(named: 'approvedBy'))).thenAnswer((_) async {});
    when(() => repo.getPostedVoucherLines(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        voucherNo: any(named: 'voucherNo'),
        voucherDate: any(named: 'voucherDate'))).thenAnswer((_) async => []);
  });

  List<Override> overrides({bool approve = false, bool edit = true}) => [
        purchaseInvoiceRepositoryProvider.overrideWithValue(repo),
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
                      'feature_code': 'PR-INV',
                      'feature_name': 'Purchase Bill',
                      'screen_name': RouteNames.purchaseInvoices,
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
        invoiceNo: any(named: 'invoiceNo'),
        invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => const PurchaseInvoiceModel(
          id: 'inv-1',
          clientId: 'client-001',
          companyId: 'company-001',
          locationId: 'loc-001',
          invoiceNo: 'PINV-001',
          invoiceDate: '2026-07-05',
          supplierId: 'sup-001',
          supplierCode: 'SUP01',
          supplierName: 'Supplier One',
          supplierInvoiceNo: 'INV-123',
          supplierInvoiceDate: '2026-07-01',
          invoiceCurrencyId: 'ccy-usd',
          invoiceCurrencyCode: 'USD',
          rateToBase: 1,
          rateToLocal: 2800,
          taxableAmount: 1000,
          taxAmount: 160,
          invoiceTotal: 1160,
          status: 'DRAFT',
        ));
    when(() => repo.getPendingGrnsForSupplier(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            supplierId: any(named: 'supplierId'),
            excludeInvoiceNo: any(named: 'excludeInvoiceNo')))
        .thenAnswer((_) async => [
              {..._grn('GRN-001'), 'billed_invoice_no': 'PINV-001'},
            ]);
  }

  Future<void> reveal(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
  }

  Future<void> pickSupplier(WidgetTester t) async {
    await t.tap(find.byKey(const Key('bill_supplier')));
    await t.pumpAndSettle();
    await t.tap(find.text('[SUP01] Supplier One').last);
    await t.pumpAndSettle();
  }

  testWidgets('phone bill: supplier, ticked receipt, supplier invoice, saved payload', (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const PurchaseInvoiceEntryScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    await pickSupplier(t);
    await reveal(t, find.byKey(const ValueKey('bill_grn_GRN-001')));
    await t.tap(find.byKey(const ValueKey('bill_grn_GRN-001')));
    await t.pumpAndSettle();
    expect(find.text('1 ticked'), findsOneWidget);

    await t.scrollUntilVisible(find.byKey(const Key('bill_supplier_invoice_no')), -200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('bill_supplier_invoice_no')), 'INV-9');
    await t.ensureVisible(find.byKey(const Key('bill_supplier_invoice_date')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('bill_supplier_invoice_date')));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('save_bill')));
    await t.pumpAndSettle();
    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        grnRefs: captureAny(named: 'grnRefs'),
        userId: any(named: 'userId'))).captured;
    final header = captured[0] as Map<String, dynamic>;
    final refs = captured[1] as List<Map<String, String>>;
    expect(header['supplier_id'], 'sup-001');
    expect(header['supplier_invoice_no'], 'INV-9');
    expect(header['invoice_currency_id'], 'ccy-usd');
    expect(header['rate_to_local'], 2800.0);
    expect(header['taxable_amount'], 1000.0);
    expect(header['tax_amount'], 160.0);
    expect(header['invoice_total'], 1160.0);
    expect(refs, [
      {'grn_no': 'GRN-001', 'grn_date': '2026-06-30'}
    ]);
  });

  testWidgets('phone refuses an amount written with a comma', (t) async {
    _phone(t);
    stubDraft();
    await pumpApp(t, const PurchaseInvoiceEntryScreen(editInvoiceNo: 'PINV-001', editInvoiceDate: '2026-07-05'),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    await reveal(t, find.byKey(const Key('bill_taxable')));
    await t.enterText(find.byKey(const Key('bill_taxable')), '1,000');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_bill')));
    await t.pumpAndSettle();
    expect(find.text('Check purchase bill'), findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'), grnRefs: any(named: 'grnRefs'), userId: any(named: 'userId')));
  });

  testWidgets('a slow total lookup for an earlier tick does not overwrite the latest', (t) async {
    _phone(t);
    final first = Completer<Map<String, double>>();
    var calls = 0;
    when(() => repo.getGrnBillingDefaults(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            grnRefs: any(named: 'grnRefs')))
        .thenAnswer((_) => ++calls == 1 ? first.future : Future.value({'taxable_amount': 2000.0, 'tax_amount': 320.0}));
    await pumpApp(t, const PurchaseInvoiceEntryScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await pickSupplier(t);

    await reveal(t, find.byKey(const ValueKey('bill_grn_GRN-002')));
    await t.tap(find.byKey(const ValueKey('bill_grn_GRN-001')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('bill_grn_GRN-002')));
    await t.pumpAndSettle();
    first.complete({'taxable_amount': 1000.0, 'tax_amount': 160.0});
    await t.pumpAndSettle();

    final taxable = t.widget<TextFormField>(
        find.descendant(of: find.byKey(const Key('bill_taxable')), matching: find.byType(TextFormField)));
    expect(taxable.controller!.text, '2000.00');
  });

  testWidgets('phone approval saves the edited bill first, then reloads', (t) async {
    _phone(t);
    stubDraft();
    when(() => repo.save(
        header: any(named: 'header'),
        grnRefs: any(named: 'grnRefs'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'PINV-001');
    await pumpApp(t, const PurchaseInvoiceEntryScreen(editInvoiceNo: 'PINV-001', editInvoiceDate: '2026-07-05'),
        overrides: overrides(approve: true), session: testSession());
    await t.pumpAndSettle();

    await reveal(t, find.byKey(const Key('bill_tax')));
    await t.enterText(find.byKey(const Key('bill_tax')), '150');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('approve_bill')));
    await t.pumpAndSettle();
    expect(find.text('Approve purchase bill'), findsOneWidget);
    await t.tap(find.text('Approve bill'));
    await t.pumpAndSettle();

    final header = verify(() => repo.save(
            header: captureAny(named: 'header'), grnRefs: any(named: 'grnRefs'), userId: any(named: 'userId')))
        .captured
        .single as Map<String, dynamic>;
    expect(header['tax_amount'], 150.0);
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'PINV-001',
        invoiceDate: '2026-07-05',
        approvedBy: any(named: 'approvedBy'))).called(1);
    verify(() => repo.getHeader(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: any(named: 'invoiceNo'),
        invoiceDate: any(named: 'invoiceDate'))).called(2);
  });

  testWidgets('a user who may approve but not edit approves the saved bill', (t) async {
    _phone(t);
    stubDraft();
    await pumpApp(t, const PurchaseInvoiceEntryScreen(editInvoiceNo: 'PINV-001', editInvoiceDate: '2026-07-05'),
        overrides: overrides(approve: true, edit: false), session: testSession());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('save_bill')), findsNothing);
    await t.tap(find.byKey(const Key('approve_bill')));
    await t.pumpAndSettle();
    await t.tap(find.text('Approve bill'));
    await t.pumpAndSettle();

    verifyNever(() => repo.save(
        header: any(named: 'header'), grnRefs: any(named: 'grnRefs'), userId: any(named: 'userId')));
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'PINV-001',
        invoiceDate: '2026-07-05',
        approvedBy: any(named: 'approvedBy'))).called(1);
  });

  testWidgets('phone list shows bill cards and the new bill button', (t) async {
    _phone(t);
    when(() => repo.listPurchaseInvoices(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            search: any(named: 'search'),
            status: any(named: 'status'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset')))
        .thenAnswer((_) async => [
              PurchaseInvoiceModel.fromJson(const {
                'id': 'inv-1',
                'client_id': 'client-001',
                'company_id': 'company-001',
                'location_id': 'loc-001',
                'invoice_no': 'PINV-001',
                'invoice_date': '2026-07-05',
                'supplier_id': 'sup-001',
                'supplier': {'account_code': 'SUP01', 'account_name': 'Supplier One'},
                'supplier_invoice_no': 'INV-123',
                'supplier_invoice_date': '2026-07-01',
                'invoice_currency_id': 'ccy-usd',
                'currency': {'currency_id': 'USD'},
                'invoice_total': 1160,
                'status': 'DRAFT',
              }),
            ]);
    await pumpApp(t, const PurchaseInvoiceListScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('bill_search')), findsOneWidget);
    expect(find.byKey(const Key('new_bill')), findsOneWidget);
    expect(find.text('Supplier One'), findsOneWidget);
    expect(find.text('Supplier invoice INV-123'), findsOneWidget);
    expect(find.text('1 bill loaded'), findsOneWidget);
  });
}
