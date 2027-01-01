import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/utils/product_lookup.dart';
import 'package:sakal/features/sales/data/models/price_master_header.dart';
import 'package:sakal/features/sales/domain/repositories/price_master_repository.dart';
import 'package:sakal/features/sales/presentation/providers/price_master_providers.dart';
import 'package:sakal/features/sales/presentation/screens/price_master_entry_screen.dart';
import 'package:sakal/features/sales/presentation/screens/price_master_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements PriceMasterRepository {}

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
    registerFallbackValue(const ProductLookup(barcodes: false, partNumbers: false));
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeMapList());
  });

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getUsers(clientId: any(named: 'clientId'), companyId: any(named: 'companyId')))
        .thenAnswer((_) async => []);
    when(() => repo.getReasons(clientId: any(named: 'clientId'), companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'rsn-1', 'description': 'Clearance'},
            ]);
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
          'cost_currency_id': 'ccy-usd',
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
    when(() => repo.getProductUoms(any())).thenAnswer((_) async => [
          {'uom_id': 'pc', 'uom': {'description': 'Piece'}, 'conversion_factor': 1, 'is_base_uom': true},
          {'uom_id': 'box', 'uom': {'description': 'Box'}, 'conversion_factor': 10, 'is_base_uom': false},
        ]);
    when(() => repo.getProductLocationCost(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            locationId: any(named: 'locationId'),
            productId: any(named: 'productId')))
        .thenAnswer((_) async => {'cost_price': 40.0, 'cost_price_specific': null});
    when(() => repo.getExchangeRate(
        companyId: any(named: 'companyId'),
        locationId: any(named: 'locationId'),
        fromCurrency: any(named: 'fromCurrency'),
        toCurrency: any(named: 'toCurrency'),
        rateDate: any(named: 'rateDate'))).thenAnswer((_) async => 1.0);
    when(() => repo.save(header: any(named: 'header'), lines: any(named: 'lines'), userId: any(named: 'userId')))
        .thenAnswer((_) async => 'PM-010');
    when(() => repo.cacheBatchLocally(
        effectiveEntryNo: any(named: 'effectiveEntryNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'))).thenAnswer((_) async {});
    when(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        entryNo: any(named: 'entryNo'),
        entryDate: any(named: 'entryDate'),
        approvedBy: any(named: 'approvedBy'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool approve = false, bool edit = true}) => [
        priceMasterRepositoryProvider.overrideWithValue(repo),
        syncEngineProvider.overrideWithValue(SyncEngine(null)),
        accessibleLocationsProvider.overrideWith((ref) async => [
              {'id': 'loc-001', 'location_name': 'Main Branch'},
            ]),
        currenciesProvider.overrideWith((ref) async => [
              {'id': 'ccy-usd', 'currency_id': 'USD', 'currency_name': 'US Dollar'},
            ]),
        baseCurrencyProvider.overrideWith((ref) async => 'USD'),
        localCurrencyProvider.overrideWith((ref) async => 'FC'),
        if (approve)
          menuProvider.overrideWith((_) => [
                MenuModule(moduleCode: 'SL', moduleName: 'Sales', serialNo: 1, groups: [
                  MenuGroup(groupCode: 'M', groupName: 'Masters', serialNo: 1, features: [
                    MenuFeature.fromJson({
                      'feature_code': 'SL-PRC',
                      'feature_name': 'Price Master',
                      'screen_name': RouteNames.salesPriceMaster,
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
        entryNo: any(named: 'entryNo'),
        entryDate: any(named: 'entryDate'))).thenAnswer((_) async => {
          'entry_no': 'PM-001',
          'entry_date': '2026-07-20',
          'effective_date': '2026-07-25',
          'status': 'DRAFT',
          'location_id': 'loc-001',
          'price_type': 'GENERIC',
          'price_currency_id': 'ccy-usd',
          'currency': {'currency_id': 'USD'},
          'rate_to_base': 1,
          'rate_to_local': 2800,
        });
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            entryNo: any(named: 'entryNo'),
            entryDate: any(named: 'entryDate')))
        .thenAnswer((_) async => [
              {
                'product_id': 'prod-001',
                'product': {'product_code': 'SP', 'product_name': 'Soap', 'cost_currency_id': 'ccy-usd'},
                'uom_id': 'pc',
                'uom': {'description': 'Piece'},
                'uom_conversion_factor': 1,
                'cost_price': 40.0,
                'margin_percent': 25.0,
                'selling_price': 50.0,
                'is_tax_inclusive': false,
              },
            ]);
  }

  Future<void> reveal(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
  }

  Future<void> scanSoap(WidgetTester t) async {
    await t.tap(find.text('Find or add product'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), '00012');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  testWidgets('phone scan prices the scanned pack and saves it', (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const PriceMasterEntryScreen(),
        overrides: overrides(), session: testSession().copyWith(enableBarcode: true));
    await t.pumpAndSettle();
    expect(find.text('Main Branch'), findsOneWidget);

    await scanSoap(t);
    await reveal(t, find.byKey(const ValueKey('price_selling_0')));
    expect(find.text('Box'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('price_selling_0')), '55');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_price')));
    await t.pumpAndSettle();

    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'), lines: captureAny(named: 'lines'), userId: any(named: 'userId'))).captured;
    final header = captured[0] as Map<String, dynamic>;
    final lines = captured[1] as List<Map<String, dynamic>>;
    expect(header['location_id'], 'loc-001');
    expect(header['price_type'], 'GENERIC');
    expect(lines.single['uom_id'], 'box');
    expect(lines.single['uom_conversion_factor'], 10.0);
    expect(lines.single['barcode'], '00012');
    expect(lines.single['cost_price'], 40.0);
    expect(lines.single['selling_price'], 55.0);
  });

  testWidgets('phone refuses a selling price written with a comma', (t) async {
    _phone(t);
    await pumpApp(t, const PriceMasterEntryScreen(),
        overrides: overrides(), session: testSession().copyWith(enableBarcode: true));
    await t.pumpAndSettle();
    await scanSoap(t);
    await reveal(t, find.byKey(const ValueKey('price_selling_0')));
    await t.enterText(find.byKey(const ValueKey('price_selling_0')), '5,5');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_price')));
    await t.pumpAndSettle();

    expect(find.text('Check price batch'), findsOneWidget);
    verifyNever(() => repo.save(header: any(named: 'header'), lines: any(named: 'lines'), userId: any(named: 'userId')));
  });

  testWidgets('a price below cost needs a reason before it saves', (t) async {
    _phone(t);
    await pumpApp(t, const PriceMasterEntryScreen(),
        overrides: overrides(), session: testSession().copyWith(enableBarcode: true));
    await t.pumpAndSettle();
    await scanSoap(t);
    await reveal(t, find.byKey(const ValueKey('price_selling_0')));
    await t.enterText(find.byKey(const ValueKey('price_selling_0')), '30');
    await t.pumpAndSettle();
    expect(find.text('Below cost: a reason is needed.'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_price')));
    await t.pumpAndSettle();
    expect(find.textContaining('priced below cost'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();

    await reveal(t, find.byKey(const ValueKey('price_reason_0')));
    await t.tap(find.byKey(const ValueKey('price_reason_0')));
    await t.pumpAndSettle();
    await t.tap(find.text('Clearance').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_price')));
    await t.pumpAndSettle();
    final lines = verify(() => repo.save(
            header: any(named: 'header'), lines: captureAny(named: 'lines'), userId: any(named: 'userId')))
        .captured
        .single as List<Map<String, dynamic>>;
    expect(lines.single['below_cost_reason_id'], 'rsn-1');
    expect(lines.single['selling_price'], 30.0);
  });

  testWidgets('phone approval saves the edited batch first, then reloads', (t) async {
    _phone(t);
    stubDraft();
    when(() => repo.save(header: any(named: 'header'), lines: any(named: 'lines'), userId: any(named: 'userId')))
        .thenAnswer((_) async => 'PM-001');
    await pumpApp(t, const PriceMasterEntryScreen(editEntryNo: 'PM-001', editEntryDate: '2026-07-20'),
        overrides: overrides(approve: true), session: testSession());
    await t.pumpAndSettle();

    await reveal(t, find.byKey(const ValueKey('price_selling_0')));
    await t.enterText(find.byKey(const ValueKey('price_selling_0')), '52');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('approve_price')));
    await t.pumpAndSettle();
    expect(find.text('Approve price batch'), findsOneWidget);
    await t.tap(find.text('Approve batch'));
    await t.pumpAndSettle();

    final lines = verify(() => repo.save(
            header: any(named: 'header'), lines: captureAny(named: 'lines'), userId: any(named: 'userId')))
        .captured
        .single as List<Map<String, dynamic>>;
    expect(lines.single['selling_price'], 52.0);
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        entryNo: 'PM-001',
        entryDate: '2026-07-20',
        approvedBy: any(named: 'approvedBy'))).called(1);
    verify(() => repo.getHeader(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        entryNo: any(named: 'entryNo'),
        entryDate: any(named: 'entryDate'))).called(2);
  });

  testWidgets('a user who may approve but not edit approves the saved batch', (t) async {
    _phone(t);
    stubDraft();
    await pumpApp(t, const PriceMasterEntryScreen(editEntryNo: 'PM-001', editEntryDate: '2026-07-20'),
        overrides: overrides(approve: true, edit: false), session: testSession());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('save_price')), findsNothing);
    expect(find.text('Find or add product'), findsNothing);
    await t.tap(find.byKey(const Key('approve_price')));
    await t.pumpAndSettle();
    await t.tap(find.text('Approve batch'));
    await t.pumpAndSettle();

    verifyNever(() => repo.save(header: any(named: 'header'), lines: any(named: 'lines'), userId: any(named: 'userId')));
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        entryNo: 'PM-001',
        entryDate: '2026-07-20',
        approvedBy: any(named: 'approvedBy'))).called(1);
  });

  testWidgets('phone list shows batch cards and the new batch button', (t) async {
    _phone(t);
    when(() => repo.listBatches(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status'),
            priceType: any(named: 'priceType'),
            locationId: any(named: 'locationId')))
        .thenAnswer((_) async => [
              PriceMasterHeader.fromJson(const {
                'id': 'pm-1',
                'entry_no': 'PM-001',
                'entry_date': '2026-07-20',
                'effective_date': '2026-07-25',
                'status': 'DRAFT',
                'price_type': 'CUSTOMER',
                'customer': {'account_code': 'C001', 'account_name': 'Kivu Traders'},
                'location': {'location_name': 'Main Branch'},
                'currency': {'currency_id': 'USD'},
                'line_count': 3,
              }),
            ]);
    await pumpApp(t, const PriceMasterListScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('price_search')), findsOneWidget);
    expect(find.byKey(const Key('new_price_batch')), findsOneWidget);
    expect(find.text('[C001] Kivu Traders'), findsOneWidget);
    expect(find.text('1 batch loaded'), findsOneWidget);
  });
}
