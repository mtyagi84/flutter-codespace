import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/config/master_type_keys.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/utils/product_lookup.dart';
import 'package:sakal/features/purchase/data/models/po_charge_line_model.dart';
import 'package:sakal/features/purchase/data/models/po_payment_term_model.dart';
import 'package:sakal/features/purchase/data/models/purchase_order_line_model.dart';
import 'package:sakal/features/purchase/data/models/purchase_order_model.dart';
import 'package:sakal/features/purchase/domain/repositories/purchase_order_repository.dart';
import 'package:sakal/features/purchase/presentation/providers/purchase_order_providers.dart';
import 'package:sakal/features/purchase/presentation/screens/purchase_order_entry_screen.dart';
import 'package:sakal/features/purchase/presentation/screens/purchase_order_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements PurchaseOrderRepository {}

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
    registerFallbackValue(
        const ProductLookup(barcodes: false, partNumbers: false));
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeMapList());
  });

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getProductsForPicker(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            search: any(named: 'search'),
            lookup: any(named: 'lookup')))
        .thenAnswer((call) async {
      final lookup = call.namedArguments[#lookup] as ProductLookup?;
      final scanned = lookup?.exact == true;
      if (scanned && call.namedArguments[#search] != '00012') return [];
      return [
        {
          'id': 'prod-001',
          'product_code': 'SP',
          'product_name': 'Soap',
          'base_uom_id': 'pc',
          'last_purchase_cost': 4,
          'uom': {'description': 'Piece'},
          if (scanned) ...{
            'matched_barcode': '00012',
            'matched_uom_id': 'box',
            'matched_uom_label': 'Box',
            'matched_uom_conversion_factor': 10,
          },
        },
      ];
    });
    for (final key in [
      MasterTypeKey.unit,
      MasterTypeKey.department,
      MasterTypeKey.consumptionArea,
      MasterTypeKey.paymentTerms,
    ]) {
      when(() => repo.getCommonMastersByType(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          typeKey: key)).thenAnswer((_) async => key == MasterTypeKey.unit
          ? [
              {'id': 'pc', 'description': 'Piece'},
              {'id': 'box', 'description': 'Box'},
            ]
          : []);
    }
    when(() => repo.getTaxGroups(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => []);
    when(() => repo.getAdditionalCharges(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => []);
    when(() => repo.getTaxGroupMemberTaxIds(any())).thenAnswer((_) async => {});
    when(() => repo.getTaxRatesByIds(
        taxIds: any(named: 'taxIds'),
        asOfDate: any(named: 'asOfDate'))).thenAnswer((_) async => {});
    when(() => repo.getUsers(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'user-001', 'full_name': 'Test User'},
            ]);
    when(() => repo.getProductUoms(any())).thenAnswer((_) async => [
          {
            'uom_id': 'pc',
            'conversion_factor': 1,
            'is_base_uom': true,
            'uom': {'description': 'Piece'},
          },
          {
            'uom_id': 'box',
            'conversion_factor': 10,
            'is_base_uom': false,
            'uom': {'description': 'Box'},
          },
        ]);
    when(() => repo.getProductStockSnapshot(
            productId: any(named: 'productId'),
            locationId: any(named: 'locationId')))
        .thenAnswer((_) async => {'current_stock': 3.0, 'reorder_level': 0.0});
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        charges: any(named: 'charges'),
        paymentTerms: any(named: 'paymentTerms'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'PO-010');
    when(() => repo.cacheOrderLocally(
        effectiveOrderNo: any(named: 'effectiveOrderNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        charges: any(named: 'charges'),
        paymentTerms: any(named: 'paymentTerms'))).thenAnswer((_) async {});
    when(() => repo.getExchangeRate(
        companyId: any(named: 'companyId'),
        locationId: any(named: 'locationId'),
        fromCurrency: any(named: 'fromCurrency'),
        toCurrency: any(named: 'toCurrency'),
        rateDate: any(named: 'rateDate'))).thenAnswer((_) async => 1.0);
    when(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        orderNo: any(named: 'orderNo'),
        orderDate: any(named: 'orderDate'),
        approvedBy: any(named: 'approvedBy'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool approve = false, bool edit = true}) => [
        purchaseOrderRepositoryProvider.overrideWithValue(repo),
        syncEngineProvider.overrideWithValue(SyncEngine(null)),
        accountsProvider.overrideWith((ref) async => [
              {
                'id': 'sup-001',
                'account_code': 'SUP-001',
                'account_name': 'Test Supplier',
                'account_nature': 'Supplier',
                'posting_allowed': true,
              },
            ]),
        accessibleLocationsProvider.overrideWith((ref) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]),
        currenciesProvider.overrideWith((ref) async => [
              {
                'id': 'ccy-usd',
                'currency_id': 'USD',
                'currency_name': 'US Dollar',
                'rate_decimal_places': 2,
              },
            ]),
        baseCurrencyProvider.overrideWith((ref) async => 'USD'),
        localCurrencyProvider.overrideWith((ref) async => 'FC'),
        if (approve)
          menuProvider.overrideWith((_) => [
                MenuModule(
                    moduleCode: 'PR',
                    moduleName: 'Purchase',
                    serialNo: 1,
                    groups: [
                      MenuGroup(
                          groupCode: 'T',
                          groupName: 'Transactions',
                          serialNo: 1,
                          features: [
                            MenuFeature.fromJson({
                              'feature_code': 'PR-PO',
                              'feature_name': 'Purchase Order',
                              'screen_name': RouteNames.purchaseOrders,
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
        orderNo: any(named: 'orderNo'),
        orderDate: any(named: 'orderDate'))).thenAnswer((_) async =>
        const PurchaseOrderModel(
          id: 'po-1',
          clientId: 'client-001',
          companyId: 'company-001',
          locationId: 'loc-001',
          locationName: 'Main Warehouse',
          orderNo: 'PO-001',
          orderDate: '2026-07-01',
          poType: 'LOCAL',
          supplierId: 'sup-001',
          supplierCode: 'SUP-001',
          supplierName: 'Test Supplier',
          poCurrencyId: 'ccy-usd',
          poCurrencyCode: 'USD',
          rateToBase: 1,
          rateToLocal: 1,
          buyerId: 'user-001',
          buyerName: 'Test User',
          status: 'DRAFT',
        ));
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            orderNo: any(named: 'orderNo'),
            orderDate: any(named: 'orderDate')))
        .thenAnswer((_) async => const [
              PurchaseOrderLineModel(
                id: 'line-1',
                serialNo: 1,
                productId: 'prod-001',
                productCode: 'SP',
                productName: 'Soap',
                uomId: 'pc',
                uomLabel: 'Piece',
                uomConversionFactor: 1,
                qtyPack: 10,
                qtyLoose: 0,
                baseQty: 10,
                rate: 4,
                discountPercent: 0,
              ),
            ]);
    when(() => repo.getCharges(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            orderNo: any(named: 'orderNo'),
            orderDate: any(named: 'orderDate')))
        .thenAnswer((_) async => <PoChargeLineModel>[]);
    when(() => repo.getPaymentTerms(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            orderNo: any(named: 'orderNo'),
            orderDate: any(named: 'orderDate')))
        .thenAnswer((_) async => <PoPaymentTermModel>[]);
  }

  Future<void> reveal(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(f, 200,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
  }

  Future<void> search(WidgetTester t, String text, {bool scan = false}) async {
    await reveal(t, find.text('Find or add product'));
    await t.tap(find.text('Find or add product'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), text);
    if (scan) {
      await t.testTextInput.receiveAction(TextInputAction.search);
    } else {
      await t.pump(const Duration(milliseconds: 350));
    }
    await t.pumpAndSettle();
  }

  Future<void> pickSupplier(WidgetTester t) async {
    await t.tap(find.byKey(const Key('order_supplier')));
    await t.pumpAndSettle();
    await t.tap(find.text('[SUP-001] Test Supplier').last);
    await t.pumpAndSettle();
    // The supplier fixture has no ledger currency, so choose one.
    await t.tap(find.byKey(const Key('order_currency')));
    await t.pumpAndSettle();
    await t.tap(find.text('USD — US Dollar').last);
    await t.pumpAndSettle();
  }

  testWidgets(
      'phone scan orders the pack unit and saves the scanned barcode',
      (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const PurchaseOrderEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(enableBarcode: true));
    await t.pumpAndSettle();
    expect(find.text('Main Warehouse'), findsOneWidget);

    await pickSupplier(t);
    await search(t, '00012', scan: true);
    await reveal(t, find.byKey(const ValueKey('order_pack_prod-001')));
    await t.enterText(
        find.byKey(const ValueKey('order_pack_prod-001')), '2');
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('save_order')));
    await t.pumpAndSettle();
    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        lines: captureAny(named: 'lines'),
        charges: any(named: 'charges'),
        paymentTerms: any(named: 'paymentTerms'),
        userId: any(named: 'userId'))).captured;
    final header = captured[0] as Map<String, dynamic>;
    final lines = captured[1] as List<Map<String, dynamic>>;
    expect(header['supplier_id'], 'sup-001');
    expect(header['location_id'], 'loc-001');
    expect(lines, hasLength(1));
    expect(lines.first['product_id'], 'prod-001');
    expect(lines.first['uom_id'], 'box');
    expect(lines.first['uom_conversion_factor'], 10.0);
    expect(lines.first['base_qty'], 20.0);
    expect(lines.first['rate'], 4.0);
    expect(lines.first['barcode'], '00012');
    expect(find.text('Draft saved — PO-010'), findsOneWidget);
  });

  testWidgets('phone refuses a quantity with a comma and does not save',
      (t) async {
    _phone(t);
    await pumpApp(t, const PurchaseOrderEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await pickSupplier(t);
    await search(t, 'Soap');
    await t.tap(find.text('Soap').last);
    await t.pumpAndSettle();
    await reveal(t, find.byKey(const ValueKey('order_pack_prod-001')));
    await t.enterText(
        find.byKey(const ValueKey('order_pack_prod-001')), '1,5');
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('save_order')));
    await t.pumpAndSettle();
    expect(find.text('Check purchase order'), findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        charges: any(named: 'charges'),
        paymentTerms: any(named: 'paymentTerms'),
        userId: any(named: 'userId')));
  });

  testWidgets('phone approval saves the edited order first, then reloads',
      (t) async {
    _phone(t);
    stubDraft();
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        charges: any(named: 'charges'),
        paymentTerms: any(named: 'paymentTerms'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'PO-001');
    await pumpApp(
        t,
        const PurchaseOrderEntryScreen(
            editOrderNo: 'PO-001', editOrderDate: '2026-07-01'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();

    await reveal(t, find.byKey(const ValueKey('order_pack_prod-001')));
    await t.enterText(
        find.byKey(const ValueKey('order_pack_prod-001')), '12');
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('approve_order')));
    await t.pumpAndSettle();
    expect(find.text('Approve purchase order'), findsOneWidget);
    await t.tap(find.text('Approve order'));
    await t.pumpAndSettle();

    final saved = verify(() => repo.save(
        header: any(named: 'header'),
        lines: captureAny(named: 'lines'),
        charges: any(named: 'charges'),
        paymentTerms: any(named: 'paymentTerms'),
        userId: any(named: 'userId'))).captured.single
        as List<Map<String, dynamic>>;
    expect(saved.single['base_qty'], 12.0);
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        orderNo: 'PO-001',
        orderDate: '2026-07-01',
        approvedBy: any(named: 'approvedBy'))).called(1);
    // Loaded once on open and once after approving.
    verify(() => repo.getHeader(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        orderNo: any(named: 'orderNo'),
        orderDate: any(named: 'orderDate'))).called(2);
  });

  testWidgets(
      'a user who may approve but not edit approves the saved order',
      (t) async {
    _phone(t);
    stubDraft();
    await pumpApp(
        t,
        const PurchaseOrderEntryScreen(
            editOrderNo: 'PO-001', editOrderDate: '2026-07-01'),
        overrides: overrides(approve: true, edit: false),
        session: testSession());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('save_order')), findsNothing);
    await t.tap(find.byKey(const Key('approve_order')));
    await t.pumpAndSettle();
    await t.tap(find.text('Approve order'));
    await t.pumpAndSettle();

    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        charges: any(named: 'charges'),
        paymentTerms: any(named: 'paymentTerms'),
        userId: any(named: 'userId')));
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        orderNo: 'PO-001',
        orderDate: '2026-07-01',
        approvedBy: any(named: 'approvedBy'))).called(1);
  });

  testWidgets('phone list shows order cards and the new order button',
      (t) async {
    _phone(t);
    when(() => repo.listOrders(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            search: any(named: 'search'),
            status: any(named: 'status'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset')))
        .thenAnswer((_) async => [
              PurchaseOrderModel.fromJson(const {
                'id': 'po-1',
                'client_id': 'client-001',
                'company_id': 'company-001',
                'location_id': 'loc-001',
                'order_no': 'PO-001',
                'order_date': '2026-07-01',
                'po_type': 'IMPORT',
                'supplier_id': 'sup-001',
                'supplier': {
                  'account_code': 'SUP01',
                  'account_name': 'Global Supplies'
                },
                'po_currency_id': 'cur-usd',
                'currency': {'currency_id': 'USD'},
                'grand_total': 2500.75,
                'status': 'APPROVED',
              }),
            ]);
    await pumpApp(t, const PurchaseOrderListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('po_search')), findsOneWidget);
    expect(find.byKey(const Key('new_po')), findsOneWidget);
    expect(find.text('Global Supplies'), findsOneWidget);
    expect(find.text('1 order loaded'), findsOneWidget);
  });
}
