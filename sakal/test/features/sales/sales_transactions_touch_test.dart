import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/utils/product_lookup.dart';
import 'package:sakal/core/utils/responsive.dart';
import 'package:sakal/features/sales/domain/repositories/cash_receipt_repository.dart';
import 'package:sakal/features/sales/presentation/providers/cash_receipt_providers.dart';
import 'package:sakal/features/sales/data/models/cash_receipt_header.dart';
import 'package:sakal/features/sales/domain/repositories/sales_delivery_repository.dart';
import 'package:sakal/features/sales/presentation/providers/sales_delivery_providers.dart';
import 'package:sakal/features/sales/domain/repositories/sales_invoice_repository.dart';
import 'package:sakal/features/sales/presentation/providers/sales_invoice_providers.dart';
import 'package:sakal/features/sales/data/models/sales_invoice_header.dart';
import 'package:sakal/features/sales/domain/repositories/sales_return_repository.dart';
import 'package:sakal/features/sales/presentation/providers/sales_return_providers.dart';
import 'package:sakal/features/sales/data/models/sales_return_header.dart';
import 'package:sakal/features/sales/domain/repositories/sales_quotation_repository.dart';
import 'package:sakal/features/sales/presentation/providers/sales_quotation_providers.dart';
import 'package:sakal/features/sales/data/models/sales_quotation_header.dart';
import 'package:sakal/features/sales/presentation/screens/sales_quotation_list_screen.dart';
import 'package:sakal/features/sales/presentation/screens/sales_return_list_screen.dart';
import 'package:sakal/features/sales/presentation/screens/credit_sales_invoice_list_screen.dart';
import 'package:sakal/features/sales/presentation/screens/cash_receipt_list_screen.dart';
import 'package:sakal/features/sales/presentation/screens/credit_sales_invoice_entry_screen.dart';
import 'package:sakal/features/sales/presentation/screens/cash_receipt_entry_screen.dart';
import 'package:sakal/features/sales/presentation/screens/sales_return_entry_screen.dart';
import 'package:sakal/features/sales/presentation/screens/sales_pending_approvals_screen.dart';
import 'package:sakal/features/sales/presentation/screens/sales_source_search.dart';
import 'package:sakal/features/sales/presentation/screens/sales_transaction_list.dart';

import '../../test_helpers/pump_app.dart';

class _CashReceipt extends Mock implements CashReceiptRepository {}

class _SalesDelivery extends Mock implements SalesDeliveryRepository {}

class _SalesInvoice extends Mock implements SalesInvoiceRepository {}

class _SalesReturn extends Mock implements SalesReturnRepository {}

class _SalesQuotation extends Mock implements SalesQuotationRepository {}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  late _CashReceipt receipt;
  late _SalesDelivery delivery;
  late _SalesInvoice invoice;
  late _SalesReturn returns;
  late _SalesQuotation quotation;
  setUp(() {
    receipt = _CashReceipt();
    delivery = _SalesDelivery();
    invoice = _SalesInvoice();
    returns = _SalesReturn();
    quotation = _SalesQuotation();
  });
  Future<void> start(WidgetTester t, Widget screen,
      {bool barcode = true, bool parts = true, bool offline = false, bool edit = true}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 720);
    addTearDown(t.view.reset);
    await pumpApp(t, TouchLayoutScope(enabled: true, child: screen),
        session: testSession(offlineMode: offline).copyWith(enableBarcode: barcode, enablePartNumber: parts),
        overrides: [
          salesInvoiceRepositoryProvider.overrideWithValue(invoice),
          salesDeliveryRepositoryProvider.overrideWithValue(delivery),
          cashReceiptRepositoryProvider.overrideWithValue(receipt),
          salesReturnRepositoryProvider.overrideWithValue(returns),
          salesQuotationRepositoryProvider.overrideWithValue(quotation),
          syncEngineProvider.overrideWithValue(SyncEngine(null)),
          accessibleLocationsProvider.overrideWith((ref) async => [
                {'id': 'loc-001', 'location_name': 'Main warehouse'}
              ]),
          currenciesProvider.overrideWith((ref) async => [
                {'id': 'USD', 'currency_id': 'USD', 'rate_decimal_places': 2}
              ]),
          accountsProvider.overrideWith((ref) async => [
                {
                  'id': 'client',
                  'account_code': 'C01',
                  'account_name': 'Customer One',
                  'account_nature': 'Customer',
                  'posting_allowed': true
                }
              ]),
          baseCurrencyProvider.overrideWith((ref) async => 'USD'),
          localCurrencyProvider.overrideWith((ref) async => 'USD'),
          menuProvider.overrideWith((_) => [
                MenuModule.fromJson({
                  'module_code': 'SALE',
                  'module_name': 'Sales',
                  'groups': [
                    {
                      'group_code': 'TX',
                      'group_name': 'Transactions',
                      'features': [
                        for (final route in [
                          RouteNames.salesReceipts,
                          RouteNames.salesReturns,
                          RouteNames.salesQuotations,
                          RouteNames.creditSalesInvoices,
                          RouteNames.salesPendingApprovals
                        ])
                          {
                            'feature_code': route,
                            'feature_name': route,
                            'screen_name': route,
                            'edit_allowed': edit,
                            'approve_allowed': edit,
                            'add_allowed': edit
                          },
                      ]
                    }
                  ]
                })
              ])
        ]);
    await t.pumpAndSettle();
  }

  Future<void> rotate(WidgetTester t) async {
    for (final size in [const Size(740, 320), const Size(1366, 1024), const Size(390, 820)]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  }

  test('source barcodes match the saved line or its own unit, with independent part settings', () {
    const line = SalesSourceItem(
        'original',
        {
          'product_code': 'W1',
          'product_name': 'Wire',
          'part_number': 'PN-9',
          'base_uom_id': 'piece',
          'barcode': 'SINGLE',
          'uoms': [
            {'uom_id': 'roll', 'barcode': 'PACK'}
          ]
        },
        serial: 2,
        unitId: 'roll',
        unit: 'Roll',
        barcode: 'SOLD',
        tracking: ['LOT1']);
    const parts = ProductLookup(barcodes: false, partNumbers: true);
    const codes = ProductLookup(barcodes: true, partNumbers: false);
    expect(line.match('PN-9', parts)?['line'], 'original');
    expect(line.match('PN-9', codes), isNull);
    expect(line.match('SOLD', parts), isNull);
    expect(line.match('SINGLE', codes.scan), isNull);
    for (final barcode in ['SOLD', 'PACK', 'LOT1']) {
      expect(line.match(barcode, codes.scan)?['line'], 'original');
    }
    expect(line.match('wir', codes)?['line'], 'original');
  });
  testWidgets('returned packs use the remaining base balance and cannot add a product', (t) async {
    when(() =>
        returns.getApprovedInvoices(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            search: any(named: 'search'))).thenAnswer((_) async => [
          {'invoice_no': 'SI-BOX', 'invoice_date': '2026-12-23', 'sale_type': 'CREDIT'}
        ]);
    when(() =>
        returns.getInvoiceLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            invoiceNo: 'SI-BOX',
            invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => [
          {
            'serial_no': 42,
            'base_qty': 25,
            'uom_conversion_factor': 12,
            'product_id': 'p',
            'product': {'product_name': 'Cables', 'product_code': 'C', 'part_number': 'PART-18'},
            'gross_amount': 250,
            'final_amount': 250
          }
        ]);
    when(() =>
        returns.getAlreadyReturnedByLine(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            invoiceNo: 'SI-BOX',
            invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => [
          {'invoice_line_serial': 42, 'base_qty': 12}
        ]);
    when(() => returns.getInvoiceCharges(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'SI-BOX',
        invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => []);
    await start(t, const SalesReturnEntryScreen(), barcode: false);
    await tap(t, find.text('Select invoice'));
    await tap(t, find.textContaining('SI-BOX ·'));
    expect(find.text('Part PART-18'), findsOneWidget);
    expect(find.byTooltip('Scan barcode'), findsNothing);
    expect(find.text('1.00'), findsNWidgets(2));
    expect(find.text('130.00'), findsWidgets);
    expect(find.text('Find or add product'), findsNothing);
    t.view.viewInsets = const FakeViewPadding(bottom: 280);
    await t.pumpAndSettle();
    expect(find.text('Save draft'), findsNothing);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(find.text('Save draft'), findsOneWidget);
  });
  void stubCredit() {
    when(() => invoice.getUserSalesControls(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          userId: any(named: 'userId'),
        )).thenAnswer((_) async => {
          'can_override_price': true,
          'can_give_discount': true,
          'max_discount_percent': 100.0,
        });
    when(() => invoice.getTaxGroups(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => <Map<String, dynamic>>[]);
    when(() => invoice.getUsersForAutocomplete(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => [
          {'id': 'user-001', 'full_name': 'Test User'},
        ]);
    when(() => invoice.getAdditionalCharges(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => <Map<String, dynamic>>[]);
    when(() => invoice.getSalesExecutivesForPicker(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => <Map<String, dynamic>>[]);
    when(() => invoice.getTaxGroupMemberTaxIds(any())).thenAnswer((_) async => <String, List<String>>{});
    when(() => invoice.getTaxRatesByIds(
          taxIds: any(named: 'taxIds'),
          asOfDate: any(named: 'asOfDate'),
        )).thenAnswer((_) async => <String, double>{});
  }

  const sourceLine = {
    'serial_no': 1,
    'product_id': 'p',
    'base_qty': 3,
    'rate': 25,
    'uom_id': 'pack',
    'uom': {'description': 'Roll'},
    'product': {
      'product_code': 'P1',
      'product_name': 'Wire',
      'part_number': 'AB-90',
      'uoms': [
        {'uom_id': 'pack', 'barcode': 'PACK-90'}
      ]
    },
  };
  const sourceHeader = {
    'customer_id': 'buyer',
    'customer': {'account_code': 'C01', 'account_name': 'Customer One'},
    'currency': {'currency_id': 'USD'},
    'location_id': 'loc-001'
  };
  for (final order in [true, false]) {
    testWidgets('credit invoice from ${order ? "order" : "quotation"} restricts lookup to its source',
        (t) async {
      stubCredit();
      if (order) {
        when(() => invoice.getOrderHeader(
                clientId: any(named: 'clientId'),
                companyId: any(named: 'companyId'),
                orderNo: 'SO-1',
                orderDate: any(named: 'orderDate')))
            .thenAnswer((_) async => {...sourceHeader, 'order_currency_id': 'USD'});
        when(() => invoice.getOrderLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            orderNo: 'SO-1',
            orderDate: any(named: 'orderDate'))).thenAnswer((_) async => [sourceLine]);
        when(() => invoice.getOrderCharges(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            orderNo: 'SO-1',
            orderDate: any(named: 'orderDate'))).thenAnswer((_) async => []);
      } else {
        when(() => invoice.getQuotationHeader(
                clientId: any(named: 'clientId'),
                companyId: any(named: 'companyId'),
                quotationNo: 'SQ-1',
                quotationDate: any(named: 'quotationDate')))
            .thenAnswer((_) async => {...sourceHeader, 'quotation_currency_id': 'USD'});
        when(() => invoice.getQuotationLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            quotationNo: 'SQ-1',
            quotationDate: any(named: 'quotationDate'))).thenAnswer((_) async => [sourceLine]);
        when(() => invoice.getQuotationCharges(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            quotationNo: 'SQ-1',
            quotationDate: any(named: 'quotationDate'))).thenAnswer((_) async => []);
      }
      await start(
          t,
          order
              ? const CreditSalesInvoiceEntryScreen(
                  newInvoiceMode: 'AGAINST_ORDER', sourceOrderNo: 'SO-1', sourceOrderDate: '2026-12-10')
              : const CreditSalesInvoiceEntryScreen(
                  newInvoiceMode: 'AGAINST_QUOTATION',
                  sourceQuotationNo: 'SQ-1',
                  sourceQuotationDate: '2026-12-10'),
          parts: false);
      expect(find.text('Find or add product'), findsNothing);
      expect(find.byTooltip('Remove item'), findsNothing);
      await tap(t, find.text('Find source item'));
      await t.enterText(find.byKey(const Key('mobile_product_search')), 'PACK-90');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(find.text('[P1] Wire'), findsOneWidget);
      expect(find.text('Part AB-90'), findsNothing);
      expect(find.text('USD 75.00'), findsWidgets);
      expect(find.text('Close details'), findsOneWidget);
      await rotate(t);
    });
  }
  testWidgets('credit approval stops on unsaved changes', (t) async {
    stubCredit();
    when(() =>
        invoice.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            invoiceNo: 'SI-D',
            invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => {
          ...sourceHeader,
          'invoice_no': 'SI-D',
          'invoice_date': '2026-12-10',
          'invoice_currency_id': 'USD',
          'status': 'DRAFT'
        });
    when(() => invoice.getLines(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'SI-D',
        invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => [sourceLine]);
    when(() => invoice.getCharges(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'SI-D',
        invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => []);
    await start(t, const CreditSalesInvoiceEntryScreen(editInvoiceNo: 'SI-D', editInvoiceDate: '2026-12-10'));
    await tap(t, find.text('Item details'));
    await t.enterText(find.widgetWithText(TextFormField, '3'), '4');
    await t.pumpAndSettle();
    await tap(t, find.text('Review approval'));
    expect(find.textContaining('Save your changes'), findsOneWidget);
    await t.pump(const Duration(seconds: 16));
    await t.pumpAndSettle();
    expect(find.textContaining('Save your changes'), findsNothing);
  });

  testWidgets('credit cancel dialog closes cleanly on a phone', (t) async {
    stubCredit();
    when(() => invoice.getHeader(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'SI-D',
        invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => {
          ...sourceHeader,
          'invoice_no': 'SI-D',
          'invoice_date': '2026-12-10',
          'invoice_currency_id': 'USD',
          'status': 'DRAFT'
        });
    when(() => invoice.getLines(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'SI-D',
        invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => [sourceLine]);
    when(() => invoice.getCharges(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'SI-D',
        invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => []);
    when(() => invoice.cancel(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: any(named: 'invoiceNo'),
        invoiceDate: any(named: 'invoiceDate'),
        reason: any(named: 'reason'),
        userId: any(named: 'userId'))).thenAnswer((_) async {});
    await start(t, const CreditSalesInvoiceEntryScreen(editInvoiceNo: 'SI-D', editInvoiceDate: '2026-12-10'));
    await tap(t, find.text('Cancel invoice'));
    await t.tap(find.text('No'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await tap(t, find.text('Cancel invoice'));
    await t.enterText(find.byType(TextFormField).last, 'Wrong customer');
    await t.tap(find.widgetWithText(FilledButton, 'Cancel Invoice'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('credit exact pack scan uses the selected unit for pricing and keeps review mandatory',
      (t) async {
    stubCredit();
    when(() => invoice.getCustomerDetails(customerId: 'client')).thenAnswer((_) async => null);
    when(() => invoice.getActivePrice(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: any(named: 'locationId'),
        productId: 'p',
        uomId: 'box',
        customerId: 'client',
        asOfDate: any(named: 'asOfDate'),
        currencyCode: 'USD')).thenAnswer((_) async => {'selling_price': 5});
    when(() => invoice.getProductsForPicker(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        search: any(named: 'search'),
        lookup: any(named: 'lookup'))).thenAnswer((i) async {
      final config = i.namedArguments[#lookup] as ProductLookup;
      return config.matches([
        {
          'id': 'p',
          'product_code': 'W1',
          'product_name': 'Wire',
          'base_uom_id': 'piece',
          'uom': {'description': 'Piece'},
          'uoms': [
            {
              'uom_id': 'box',
              'barcode': '012301',
              'conversion_factor': 6,
              'uom': {'description': 'Box'}
            }
          ]
        }
      ], i.namedArguments[#search]);
    });
    await start(t, const CreditSalesInvoiceEntryScreen(), parts: false);
    expect(find.byTooltip('Scan barcode'), findsOneWidget);
    await tap(t, find.text('Select customer'));
    await tap(t, find.text('[C01] Customer One'));
    await tap(t, find.text('Find or add product'));
    await t.enterText(find.byKey(const Key('mobile_product_search')), '012301');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.textContaining('Box'), findsOneWidget);
    expect(find.text('012301'), findsOneWidget);
    expect(find.text('USD 30.00'), findsWidgets);
    expect(find.text('Confirm & save'), findsNothing);
    await tap(t, find.text('Review'));
    expect(find.text('Confirm & save'), findsOneWidget);
  });

  testWidgets('credit invoice searches by part without a barcode and reviews without posting', (t) async {
    stubCredit();
    when(() => invoice.getCustomerDetails(customerId: 'client')).thenAnswer((_) async => null);
    when(() => invoice.getActivePrice(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: any(named: 'locationId'),
        productId: 'p',
        uomId: 'piece',
        customerId: 'client',
        asOfDate: any(named: 'asOfDate'),
        currencyCode: 'USD')).thenAnswer((_) async => {'selling_price': 25});
    when(() => invoice.getProductsForPicker(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        search: any(named: 'search'),
        lookup: any(named: 'lookup'))).thenAnswer((i) async {
      final config = i.namedArguments[#lookup] as ProductLookup;
      return config.matches([
        {
          'id': 'p',
          'product_code': 'W1',
          'product_name': 'Wire',
          'part_number': 'PN-9',
          'base_uom_id': 'piece',
          'uom': {'description': 'Piece'}
        }
      ], i.namedArguments[#search]);
    });
    await start(t, const CreditSalesInvoiceEntryScreen(), barcode: false);
    expect(find.byTooltip('Scan barcode'), findsNothing);
    await tap(t, find.text('Select customer'));
    await tap(t, find.text('[C01] Customer One'));
    await tap(t, find.text('Find or add product'));
    await t.enterText(find.byKey(const Key('mobile_product_search')), 'PN-9');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    await tap(t, find.text('Wire'));
    expect(find.text('[W1] Wire'), findsOneWidget);
    await rotate(t);
    await tap(t, find.text('Review'));
    expect(find.text('Review credit invoice'), findsOneWidget);
    expect(find.text('Confirm & save'), findsOneWidget);
    await tap(t, find.text('Back to editing'));
    expect(find.text('[W1] Wire'), findsOneWidget);
  });
  testWidgets('cash receipt shows both amounts and allocations on review', (t) async {
    when(() => receipt.getCompanyCurrencies(companyId: any(named: 'companyId')))
        .thenAnswer((_) async => {'base_currency': 'USD', 'local_currency': 'FC'});
    when(() => receipt.getUsersForAutocomplete(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => []);
    when(() => receipt.getQuickInvoiceSetup(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          userId: any(named: 'userId'),
        )).thenAnswer((_) async => {
          'location_id': 'loc-001',
          'location': {'location_name': 'Main Branch'},
          'local_cash_account': {'account_code': 'CASH-L', 'account_name': 'Local Cash'},
          'base_cash_account': {'account_code': 'CASH-B', 'account_name': 'Base Cash'},
        });
    when(() => receipt.getExchangeRate(
          companyId: any(named: 'companyId'),
          locationId: any(named: 'locationId'),
          fromCurrency: 'USD',
          toCurrency: 'FC',
          rateDate: any(named: 'rateDate'),
        )).thenAnswer((_) async => 2.0);
    when(() => receipt.getExchangeRate(
          companyId: any(named: 'companyId'),
          locationId: any(named: 'locationId'),
          fromCurrency: 'EUR',
          toCurrency: 'USD',
          rateDate: any(named: 'rateDate'),
        )).thenAnswer((_) async => 1.1);
    when(() => receipt.getExchangeRate(
          companyId: any(named: 'companyId'),
          locationId: any(named: 'locationId'),
          fromCurrency: 'EUR',
          toCurrency: 'FC',
          rateDate: any(named: 'rateDate'),
        )).thenAnswer((_) async => 2.5);
    when(() => receipt.getHeader(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          receiptNo: any(named: 'receiptNo'),
        )).thenAnswer((_) async => {
          'receipt_no': 'CR-001',
          'receipt_date': '2026-07-20',
          'status': 'DRAFT',
          'customer_id': 'cust-001',
          'customer': {'account_code': 'CUS01', 'account_name': 'Customer One'},
          'local_amount': 300,
          'base_amount': 100,
          'remarks': 'Original remarks',
          'created_by': 'user-001',
          'approved_by': null,
          'location_id': 'loc-001',
          'location': {'location_name': 'Main Branch'},
        });
    when(() => receipt.getPendingBills(
          companyId: any(named: 'companyId'),
          locationId: any(named: 'locationId'),
          accountId: any(named: 'accountId'),
        )).thenAnswer((_) async => [
          {
            'inv_bill_no': 'SI-001',
            'inv_bill_date': '2026-07-10',
            'party_currency': 'EUR',
            'balance_amount': 700,
          },
        ]);
    when(() => receipt.getLines(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          receiptNo: any(named: 'receiptNo'),
          receiptDate: any(named: 'receiptDate'),
        )).thenAnswer((_) async => [
          {
            'inv_bill_no': 'SI-001',
            'inv_bill_date': '2026-07-10',
            'applied_amount_local': 500,
          },
        ]);
    await start(t, const CashReceiptEntryScreen(editReceiptNo: 'CR-001'));
    await rotate(t);
    await tap(t, find.text('Review'));
    expect(find.text('FC 300.00'), findsOneWidget);
    expect(find.text('USD 100.00'), findsOneWidget);
    expect(find.text('Save & collect'), findsOneWidget);
    await tap(t, find.text('Back to editing'));
  });
  testWidgets('new return only finds invoice lines and preserves the remaining balance', (t) async {
    when(() => returns.getApprovedInvoices(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
        )).thenAnswer((_) async => [
          {
            'invoice_no': 'SI-001',
            'invoice_date': '2026-07-15',
            'customer': {'account_code': 'CUS01', 'account_name': 'Customer One'},
            'sale_type': 'CREDIT',
            'stock_dispatch_mode': 'DEFERRED',
            'cash_collection_mode': 'DEFERRED',
            'collected_amount_local': 0,
            'collected_amount_base': 0,
          },
        ]);
    when(() => returns.getInvoiceLines(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          invoiceNo: any(named: 'invoiceNo'),
          invoiceDate: any(named: 'invoiceDate'),
        )).thenAnswer((_) async => [
          {
            'serial_no': 1,
            'product_id': 'prod-001',
            'product': {
              'product_code': 'WID-A',
              'product_name': 'Widget A',
              'tracking_type': 'NONE',
              'barcode': 'BOX-01'
            },
            'base_qty': 10, // invoice's own original invoiced qty
            'gross_amount': 250,
            'tax_amount': 40,
            'final_amount': 290,
          },
        ]);
    when(() => returns.getAlreadyReturnedByLine(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          invoiceNo: any(named: 'invoiceNo'),
          invoiceDate: any(named: 'invoiceDate'),
        )).thenAnswer((_) async => [
          {"invoice_line_serial": 1, "base_qty": 4}
        ]);
    when(() => returns.getInvoiceCharges(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: any(named: 'invoiceNo'),
        invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => []);
    await start(t, const SalesReturnEntryScreen());
    expect(find.text('Find or add product'), findsNothing);
    await tap(t, find.text('Select invoice'));
    await tap(t, find.textContaining('SI-001 ·'));
    expect(find.text('6.00'), findsOneWidget);
    expect(find.byTooltip('Scan barcode'), findsOneWidget);
    await tap(t, find.text('Find source item'));
    await t.enterText(find.byKey(const Key('mobile_product_search')), 'BOX-01');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('6.00'), findsOneWidget);
    await rotate(t);
    expect(find.text('Find source item'), findsOneWidget);
  });
  testWidgets('quotation list keeps mobile search after rotation', (t) async {
    when(() => quotation.listQuotations(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
          status: any(named: 'status'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) async => [
          SalesQuotationHeader.fromJson(const {
            'quotation_no': 'SQ-001',
            'quotation_date': '2026-07-01',
            'valid_until_date': '2099-01-01',
            'customer_type': 'CUSTOMER',
            'party_name': 'Acme Traders',
            'status': 'SENT',
            'grand_total': 1000.0,
            'currency': {'currency_id': 'USD'},
          }),
        ]);
    await start(t, const SalesQuotationListScreen(), edit: false);
    expect(find.byType(SalesTransactionCard), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
    await t.enterText(find.byType(TextField), 'unmatched');
    await t.pumpAndSettle();
    expect(find.byType(SalesTransactionCard), findsNothing);
    await t.enterText(find.byType(TextField), 'acme');
    await t.pumpAndSettle();
    await rotate(t);
    expect(find.byType(SalesTransactionCard), findsOneWidget);
  });
  testWidgets('receipt list keeps mobile search after rotation', (t) async {
    when(() => receipt.listReceipts(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
          status: any(named: 'status'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) async => [
          CashReceiptHeader.fromJson(const {
            'receipt_no': 'CR-001',
            'receipt_date': '2026-07-15',
            'customer': {'account_code': 'CUST04', 'account_name': 'Delta LLC'},
            'location': {'location_name': 'Shop A'},
            'local_amount': 750.0,
            'base_amount': 0,
            'status': 'DRAFT',
          }),
        ]);
    await start(t, const CashReceiptListScreen(), edit: false);
    expect(find.byType(SalesTransactionCard), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
    await t.enterText(find.byType(TextField), 'unmatched');
    await t.pumpAndSettle();
    expect(find.byType(SalesTransactionCard), findsNothing);
    await t.enterText(find.byType(TextField), 'delta');
    await t.pumpAndSettle();
    await rotate(t);
    expect(find.byType(SalesTransactionCard), findsOneWidget);
  });
  testWidgets('return list keeps mobile search after rotation', (t) async {
    when(() => returns.listReturns(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
          status: any(named: 'status'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) async => [
          SalesReturnHeader.fromJson(const {
            'return_no': 'SR-001',
            'return_date': '2026-07-10',
            'invoice_no': 'INV-100',
            'customer': {'account_code': 'CUST01', 'account_name': 'Acme Traders'},
            'return_total': 150.5,
            'status': 'DRAFT',
          }),
        ]);
    await start(t, const SalesReturnListScreen(), edit: false);
    expect(find.byType(SalesTransactionCard), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
    await t.enterText(find.byType(TextField), 'unmatched');
    await t.pumpAndSettle();
    expect(find.byType(SalesTransactionCard), findsNothing);
    await t.enterText(find.byType(TextField), 'acme');
    await t.pumpAndSettle();
    await rotate(t);
    expect(find.byType(SalesTransactionCard), findsOneWidget);
  });
  testWidgets('credit invoice list keeps mobile search after rotation', (t) async {
    when(() => invoice.listInvoices(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
          status: any(named: 'status'),
          saleType: any(named: 'saleType'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) async => [
          SalesInvoiceHeader.fromJson({
            'invoice_no': 'SI-001',
            'invoice_date': '2026-07-01',
            'sale_type': 'CREDIT',
            'customer': {'account_name': 'Cash Customer'},
            'party_name': '',
            'status': 'DRAFT',
            'grand_total': 100.0,
            'currency': {'currency_id': 'USD'},
          }),
        ]);
    await start(t, const CreditSalesInvoiceListScreen(), edit: false);
    expect(find.byType(SalesTransactionCard), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
    await t.enterText(find.byType(TextField), 'unmatched');
    await t.pumpAndSettle();
    expect(find.byType(SalesTransactionCard), findsNothing);
    await t.enterText(find.byType(TextField), 'cash');
    await t.pumpAndSettle();
    await rotate(t);
    expect(find.byType(SalesTransactionCard), findsOneWidget);
  });

  testWidgets('approval queue blocks offline posting', (t) async {
    await start(t, const SalesPendingApprovalsScreen(), offline: true);
    expect(find.textContaining('Go online'), findsOneWidget);
    expect(find.text('Post all eligible'), findsNothing);
  });

  testWidgets('approval filter never posts hidden documents, confirmation can be declined', (t) async {
    when(() => invoice.listDraftInvoicesForReview(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId'), locationId: 'loc-001'))
        .thenAnswer((_) async => [
              {
                'invoice_no': 'SI-04',
                'invoice_date': '2026-12-20',
                'grand_total': 123,
                'party_name': 'Alice',
                'sale_type': 'CREDIT'
              }
            ]);
    when(() => returns.listDraftReturnsForReview(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: 'loc-001')).thenAnswer((_) async => []);
    when(() => delivery.listDraftDeliveriesForReview(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: 'loc-001')).thenAnswer((_) async => []);
    when(() => receipt.listDraftReceiptsForReview(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: 'loc-001')).thenAnswer((_) async => []);
    when(() =>
        invoice.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            invoiceNo: 'SI-04',
            invoiceDate: any(named: 'invoiceDate'))).thenAnswer((_) async => [
          {
            'product_id': 'prod',
            'product': {'product_code': 'W', 'product_name': 'Wire'},
            'base_qty': 2
          }
        ]);
    when(() => invoice.getStockPreview(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: 'loc-001',
        productId: 'prod')).thenAnswer((_) async => {'current_stock': 1});
    await start(t, const SalesPendingApprovalsScreen());
    await tap(t, find.byType(DropdownButtonFormField<String>));
    await tap(t, find.text('Main warehouse').last);
    await rotate(t);
    expect(find.text('Post all eligible'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'wire');
    await t.pumpAndSettle();
    expect(find.text('Post all eligible'), findsNothing);
    await tap(t, find.textContaining('Sales Invoice · SI-04'));
    expect(find.textContaining('On hand'), findsOneWidget);
    await tap(t, find.text('Review & post'));
    await tap(t, find.text('Back to editing'));
    verifyNever(() => invoice.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        invoiceNo: 'SI-04',
        invoiceDate: any(named: 'invoiceDate'),
        approvedBy: any(named: 'approvedBy')));
  });
}
