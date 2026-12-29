import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:sakal/features/purchase/presentation/screens/grn_entry_screen.dart';
import 'package:sakal/features/sales/presentation/screens/sales_invoice_entry_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/database/app_database.dart';
import 'package:sakal/core/database/datasources/generic_lookup_local_ds.dart';
import 'package:sakal/core/database/datasources/offline_pricing_local_ds.dart';
import 'package:sakal/core/network/dio_client.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/sync/master_data_modules.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/utils/product_lookup.dart';
import 'package:sakal/features/purchase/presentation/providers/grn_providers.dart';
import 'package:sakal/features/sales/presentation/providers/sales_invoice_providers.dart';

import '../../test_helpers/pump_app.dart';

const client = 'client-001', company = 'company-001', location = 'loc-001';
const lookup = ProductLookup(barcodes: true, partNumbers: true);

Map<String, dynamic> price(String id, String date, int amount,
        [String? customer]) =>
    {
      'id': id,
      'entry_no': id,
      'location_id': location,
      'product_id': 'paper',
      'uom_id': 'sheet',
      'price_type': customer == null ? 'GENERIC' : 'CUSTOMER',
      'customer_id': customer,
      'effective_date': date,
      'selling_price': amount,
      'header': {
        'currency': {'currency_id': 'USD'}
      },
    };

void main() {
  late AppDatabase db;
  late ProviderContainer scope;
  late List<String> calls;
  late Map<String, List<Map<String, dynamic>>> data;
  final session = testSession(offlineMode: true);
  final dio = DioClient.instance;
  final previous = dio.interceptors.toList();

  Future<void> refresh(String key) async {
    await masterDataModules
        .singleWhere((m) => m.key == key)
        .sync(db, testSession());
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    scope = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      sessionProvider.overrideWith((_) => session),
    ]);
    calls = [];
    data = {
      '/ric_companies': [
        {
          'id': company,
          'base_currency': 'USD',
          'local_currency': 'ZMW',
          'cash_sale_currency': 'BASE'
        }
      ],
      '/rim_currencies': [
        {'id': 'usd', 'currency_id': 'USD', 'rate_decimal_places': 4},
        {'id': 'zmw', 'currency_id': 'ZMW', 'rate_decimal_places': 2},
      ],
      '/ric_locations': [
        {'id': 'other', 'location_name': 'Other'},
        {'id': location, 'location_name': 'Main'}
      ],
      '/v_user_accessible_locations': [
        {'id': location, 'location_name': 'Main'}
      ],
      '/v_rim_accounts_with_parent': [
        for (final kind in ['Customer', 'Supplier'])
          {
            'id': kind,
            'account_name': kind,
            'account_code': kind,
            'account_nature': kind,
            'posting_allowed': true,
            'rim_currencies': {'currency_id': 'ZMW'}
          },
        {'id': 'group', 'account_nature': 'Customer', 'posting_allowed': false},
      ],
      '/rim_products': [
        {
          'id': 'paper',
          'client_id': client,
          'company_id': company,
          'product_code': 'ZZP',
          'product_name': 'White paper',
          'part_number': 'PART-A',
          'barcode': '0005',
          'base_uom_id': 'sheet',
          'purchase_tax_group_id': 'in',
          'sales_tax_group_id': 'out',
          'force_invoice_currency_id': 'usd'
        },
      ],
      '/rim_product_uom': [
        {
          'product_id': 'paper',
          'uom_id': 'sheet',
          'is_base_uom': true,
          'uom': {'description': 'Sheet'}
        },
        {
          'product_id': 'paper',
          'uom_id': 'box',
          'barcode': '0099',
          'conversion_factor': 25,
          'uom': {'description': 'Box'}
        },
      ],
      '/rim_common_master_types': [
        {'id': 'unit'}
      ],
      '/rim_common_masters': [
        {'id': 'sheet', 'description': 'Sheet'}
      ],
      '/rim_tax_groups': [
        {'id': 'in', 'group_name': 'Input'}
      ],
      '/ric_user_quick_invoice_setup': [
        {
          'location_id': location,
          'cash_customer_id': 'Customer',
          'cash_customer': {
            'account_code': 'Customer',
            'account_name': 'Customer'
          },
          'location': {'location_name': 'Main'}
        }
      ],
      '/ric_user_sales_controls': [
        {'can_override_price': true}
      ],
      '/rid_price_master_lines': [
        price('future', '2030-01-01', 50),
        price('general', '2026-01-01', 4),
        price('specific', '2025-01-01', 3, 'Customer'),
      ],
      '/rim_exchange_rates': [
        for (final code in ['ZMW', 'EUR'])
          {
            'id': code,
            'location_id': location,
            'from_currency': 'USD',
            'to_currency': code,
            'rate_date': '2026-01-01',
            'exchange_rate': code == 'ZMW' ? 20 : 2
          }
      ],
    };
    // Resolve ALL reads/writes locally, including unexpected ones. No HTTP.
    dio.interceptors
      ..clear()
      ..add(InterceptorsWrapper(onRequest: (r, h) {
        calls.add(r.path);
        if (r.path == '/rid_price_master_lines' ||
            r.path == '/rim_exchange_rates') {
          expect(r.queryParameters['location_id'], 'in.(loc-001)');
          expect(r.queryParameters['is_deleted'], 'eq.false');
          if (r.path == '/rid_price_master_lines') {
            expect(r.queryParameters['status'], 'eq.APPROVED');
          }
        }
        h.resolve(Response(
            requestOptions: r,
            statusCode: 200,
            data: r.method == 'POST'
                ? 'TEST-${calls.length}'
                : data[r.path] ?? []));
      }));
    for (final m in masterDataModules) {
      if (m.key != 'POS_BATCH_SERIAL_STOCK') await m.sync(db, testSession());
    }
    calls.clear();
  });

  tearDown(() async {
    dio.interceptors
      ..clear()
      ..addAll(previous);
    scope.dispose();
    await db.close();
  });

  test('offline company currencies, account flags and user location grants',
      () async {
    expect(await scope.read(baseCurrencyProvider.future), 'USD');
    expect(await scope.read(localCurrencyProvider.future), 'ZMW');
    expect(await scope.read(cashSaleCurrencyProvider.future), 'USD');
    expect(
        (await scope.read(currenciesProvider.future))
            .first['rate_decimal_places'],
        4);
    final accounts = await scope.read(accountsProvider.future);
    expect(
        accounts.where((a) => a['posting_allowed'] == true).map((a) => a['id']),
        unorderedEquals(['Customer', 'Supplier']));
    expect((await scope.read(accessibleLocationsProvider.future)).single['id'],
        location);
    expect(calls, isEmpty);
    data['/v_user_accessible_locations'] = [];
    data['/ric_companies']!.single['cash_sale_currency'] = 'LOCAL';
    await refresh('LOCATIONS_CURRENCIES');
    // Use a fresh session, as in an online refresh followed by offline login.
    scope.read(sessionProvider.notifier).state = testSession(offlineMode: true);
    expect(await scope.read(accessibleLocationsProvider.future), isEmpty);
    expect(await scope.read(cashSaleCurrencyProvider.future), 'ZMW');
  });

  test(
      'GRN and Invoice search the synced catalog and exact packs with no remote fallback',
      () async {
    await db.batch((batch) {
      for (var i = 0; i < 501; i++) {
        batch.insert(
            db.productsCache,
            ProductsCacheCompanion.insert(
                id: 'x$i',
                clientId: client,
                companyId: company,
                productCode: 'X$i',
                productName: 'Test $i'));
      }
      batch.insert(
          db.productsCache,
          ProductsCacheCompanion.insert(
              id: 'foreign',
              clientId: client,
              companyId: 'other',
              productCode: 'ZZP',
              productName: 'White paper'));
    });
    final grn = scope.read(grnRepositoryProvider);
    final sales = scope.read(salesInvoiceRepositoryProvider);
    final result = await grn.getProductsForPicker(
        clientId: client, companyId: company, search: 'paper', lookup: lookup);
    expect(result.single['purchase_tax_group_id'], 'in');
    expect(result.single['uom']['description'], 'Sheet');
    final pack = await grn.getProductByBarcode(
        clientId: client, companyId: company, barcode: '0099');
    expect(pack?['matched_uom_id'], 'box');
    expect(pack?['matched_uom_conversion_factor'], 25);
    expect(
        await grn.getProductByBarcode(
            clientId: client, companyId: company, barcode: 'PART-A'),
        isNull);
    expect((await grn.getProductUoms('paper')).length, 2);
    // A product with just a base unit need not have a rim_product_uom row.
    await db.delete(db.productUomCache).go();
    expect((await grn.getProductUoms('paper')).single['uom']['description'],
        'Sheet');
    expect(
        (await grn.getCommonMastersByType(
                clientId: client, companyId: company, typeKey: 'UNIT'))
            .single['id'],
        'sheet');
    expect(
        (await grn.getTaxGroups(clientId: client, companyId: company))
            .single['id'],
        'in');
    expect(
        await grn.getProductLastCostPrice(
            productId: 'paper', locationId: location),
        isNull);
    final part = await sales.getProductsForPicker(
        clientId: client, companyId: company, search: 'part-a', lookup: lookup);
    expect(part.single['sales_tax_group_id'], 'out');
    expect(part.single['force_invoice_currency_id'], 'usd');
    final base = await sales.getProductsForPicker(
        clientId: client,
        companyId: company,
        search: '0005',
        lookup: lookup.scan);
    expect(base.single['matched_barcode'], '0005');
    expect(calls, isEmpty);
  });

  test(
      'offline price priority, location, UOM, date, base, inverse and cross rates',
      () async {
    final sales = scope.read(salesInvoiceRepositoryProvider);
    final grn = scope.read(grnRepositoryProvider);
    Future<Map<String, dynamic>?> priceFor(String customer,
            {String unit = 'sheet', String date = '2026-01-02'}) =>
        sales.getActivePrice(
            clientId: client,
            companyId: company,
            locationId: location,
            customerId: customer,
            productId: 'paper',
            uomId: unit,
            asOfDate: date,
            currencyCode: 'ZMW');
    expect((await priceFor('Customer'))?['selling_price'], 60);
    expect((await priceFor('Other'))?['selling_price'], 80);
    expect(await priceFor('Customer', unit: 'box'), isNull);
    expect(await priceFor('Customer', date: '2025-10-01'), isNull);
    expect(
        await sales.getExchangeRate(
            companyId: company,
            locationId: location,
            fromCurrency: 'ZMW',
            toCurrency: 'USD',
            rateDate: '2026-01-01'),
        .05);
    expect(
        await grn.getExchangeRate(
            companyId: company,
            locationId: location,
            fromCurrency: 'EUR',
            toCurrency: 'ZMW',
            rateDate: '2026-01-01'),
        10);
    expect(
        await grn.getExchangeRate(
            companyId: company,
            locationId: 'other',
            fromCurrency: 'EUR',
            toCurrency: 'ZMW',
            rateDate: '2026-01-01'),
        isNull);
    expect(calls, isEmpty);
  });

  test('refresh removes withdrawn user setup, approval flags and prices',
      () async {
    final sales = scope.read(salesInvoiceRepositoryProvider);
    Future<Map<String, dynamic>?> setup() => sales.getQuickInvoiceSetup(
        clientId: client, companyId: company, userId: session.userId);
    expect((await setup())?['location_id'], location);
    expect(
        await sales.getQuickInvoiceSetup(
            clientId: client, companyId: 'other', userId: session.userId),
        isNull);
    expect(calls, isEmpty);
    data['/ric_user_quick_invoice_setup'] = [];
    data['/ric_user_sales_controls'] = [];
    await refresh('SALES_INVOICE_SETUP');
    expect(await setup(), isNull);
    expect(
        await sales.getUserSalesControls(
            clientId: client, companyId: company, userId: session.userId),
        isNull);
    await OfflinePricingLocalDs(db, session).replacePrices([]);
    expect(
        await sales.getActivePrice(
            clientId: client,
            companyId: company,
            locationId: location,
            productId: 'paper',
            uomId: 'sheet',
            customerId: 'Customer',
            asOfDate: '2026-01-01',
            currencyCode: 'USD'),
        isNull);
  });

  test('missing company config fails closed and never fetches over the network',
      () async {
    await GenericLookupLocalDs(db).replaceLookups(
        cacheKey: 'COMPANY_CURRENCY_CONFIG',
        clientId: client,
        companyId: company,
        rows: []);
    await expectLater(
        scope.read(baseCurrencyProvider.future), throwsA(isA<StateError>()));
    expect(calls, isEmpty);
  });

  test(
      'simulated reconnect drains Direct cash, credit and GRN once through existing save endpoints',
      () async {
    final sync = scope.read(syncEngineProvider);
    for (final type in ['CASH', 'CREDIT', 'GRN']) {
      final receipt = type == 'GRN';
      await sync.enqueue(
          documentType: receipt ? 'GRN' : 'SALES_INVOICE',
          documentId: 'LOCAL-$type',
          endpoint: receipt ? '/rpc/fn_save_grn' : '/rpc/fn_save_sales_invoice',
          payload: {
            'p_header': {
              'client_id': client,
              'company_id': company,
              if (!receipt) 'sale_type': type
            }
          });
    }
    expect(await sync.pendingCount(), 3);
    expect(calls, isEmpty);
    expect((await sync.syncAll()).synced, 3);
    expect(await sync.pendingCount(), 0);
    expect((await sync.syncAll()).total, 0);
    expect(
        calls,
        unorderedEquals([
          '/rpc/fn_save_sales_invoice',
          '/rpc/fn_save_sales_invoice',
          '/rpc/fn_save_grn'
        ]));
  });

  test('failed draft cache write rolls back the queue insert or edit',
      () async {
    final engine = scope.read(syncEngineProvider);
    Future<String> save(String? id, int quantity, {bool fail = false}) =>
        engine.queueDraft(
          documentType: 'GRN',
          numberField: 'grn_no',
          endpoint: '/rpc/fn_save_grn',
          payload: {
            'p_user_id': session.userId,
            'p_header': {
              'client_id': client,
              'company_id': company,
              'grn_no': id,
              'qty': quantity
            }
          },
          cache: (_) async {
            if (fail) throw StateError('Simulated cache failure');
          },
        );
    await expectLater(save(null, 1, fail: true), throwsStateError);
    expect(await engine.pendingCount(), 0);
    final id = await save(null, 1);
    await expectLater(save(id, 2, fail: true), throwsStateError);
    expect((await db.select(db.pendingSyncQueue).getSingle()).payload,
        contains('"qty":1'));
    expect((await engine.syncAll()).synced, 1);
    await expectLater(save(id, 3), throwsStateError);
    expect(await engine.pendingCount(), 0);
  });

  for (final kind in ['Cash', 'Credit', 'GRN']) {
    testWidgets(
        'Direct $kind on phone loads synced data and queues a draft offline',
        (t) async {
      t.view.physicalSize = Size(kind == 'Credit' ? 320 : 390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final isReceipt = kind == 'GRN';
      if (kind == 'Credit') {
        // A regular credit draft uses the customer's currency. Forced-currency
        // items have their own split-invoice flow, which cannot be re-saved.
        data['/rim_products']!.single.remove('force_invoice_currency_id');
        await t.runAsync(() => refresh('PRODUCTS_PRICING'));
        calls.clear();
      }
      // Use the ordinary Riverpod repositories and real in-memory Drift tables.
      await pumpApp(t,
          isReceipt ? const GrnEntryScreen() : const SalesInvoiceEntryScreen(),
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          session: session);
      await t.pumpAndSettle();
      Future<void> tap(Finder target) async {
        expect(target, findsOneWidget,
            reason: t
                .widgetList<Text>(find.byType(Text))
                .map((t) => t.data)
                .join(' | '));
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      if (isReceipt) {
        await tap(find.byKey(const Key('grn_supplier_picker')));
        await tap(find.text('[Supplier] Supplier'));
      } else if (kind == 'Credit') {
        await tap(find.text('Credit'));
        // Selecting Credit focuses the customer field and opens the picker.
        // The field underneath it is no longer a tap target.
        expect(find.byKey(const Key('invoice_customer_picker')).hitTestable(), findsNothing);
        await tap(find.text('[Customer] Customer').hitTestable());
      }
      await tap(find.text(isReceipt ? 'Add Item' : 'Find or add product'));
      await tap(find.text('White paper'));
      if (isReceipt) {
        await t.enterText(find.byKey(const Key('grn_line_qty_0')), '2');
        await t.enterText(find.byKey(const Key('grn_line_rate_0')), '3');
        await t.pumpAndSettle();
        await tap(find.byKey(const Key('btn_save')));
      } else {
        await tap(find.byKey(const Key('review_invoice')));
        expect(find.text('Confirm & queue'), findsOneWidget);
        expect(await scope.read(syncEngineProvider).pendingCount(), 0);
        await tap(find.byKey(const Key('confirm_invoice')));
      }
      expect(calls, isEmpty);
      expect(t.takeException(), isNull);
      final queued = await db.select(db.pendingSyncQueue).get();
      expect(queued.length, 1,
          reason: t
              .widgetList<Text>(find.byType(Text))
              .map((t) => t.data)
              .join(' | '));
      expect(queued.single.synced, isFalse);
      expect(queued.single.documentType, isReceipt ? 'GRN' : 'SALES_INVOICE');
      expect(queued.single.payload, contains('paper'));
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      if (isReceipt) {
        await t.enterText(find.byKey(const Key('grn_line_qty_0')), '3');
        await tap(find.byKey(const Key('btn_save')));
      } else {
        await tap(find.byKey(const Key('review_invoice')));
        await tap(find.byKey(const Key('confirm_invoice')));
      }
      final again = await db.select(db.pendingSyncQueue).get();
      expect(again.length, 1,
          reason: 'An edit must not enqueue a second draft');
      expect(again.single.documentId, queued.single.documentId);
      expect(again.single.payload, isNot(contains('LOCAL-')));
      if (isReceipt) expect(again.single.payload, contains('"qty_pack":3'));
      expect(calls, isEmpty);
      final engine = scope.read(syncEngineProvider);
      final synced = await t.runAsync(() => engine.syncAll());
      expect(synced?.synced, 1);
      expect((await engine.syncAll()).total, 0);
      expect(calls,
          [isReceipt ? '/rpc/fn_save_grn' : '/rpc/fn_save_sales_invoice']);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    });
  }
}
