import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/features/sales/data/models/sales_order_header.dart';
import 'package:sakal/features/sales/domain/repositories/sales_order_repository.dart';
import 'package:sakal/features/sales/presentation/providers/sales_order_providers.dart';
import 'package:sakal/features/sales/presentation/screens/sales_order_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class MockSalesOrderRepository extends Mock implements SalesOrderRepository {}

void main() {
  late MockSalesOrderRepository mockRepo;

  setUp(() {
    mockRepo = MockSalesOrderRepository();
  });

  List<Override> overrides() => [
        salesOrderRepositoryProvider.overrideWithValue(mockRepo),
        syncEngineProvider.overrideWithValue(SyncEngine(null)),
      ];

  testWidgets('shows a loading indicator before the first page resolves', (tester) async {
    when(() => mockRepo.listOrders(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
          status: any(named: 'status'),
          orderMode: any(named: 'orderMode'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) => Completer<List<SalesOrderHeader>>().future);

    await pumpApp(tester, const SalesOrderListScreen(), overrides: overrides(), session: testSession());
    await tester.pump(); // let initState's postFrameCallback fire and _load() start

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  void stubOrders({bool longValues = false}) {
    when(() => mockRepo.listOrders(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
          status: any(named: 'status'),
          orderMode: any(named: 'orderMode'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((call) async {
      final orders = [
        SalesOrderHeader.fromJson({
          'order_no': 'SO-001',
          'order_date': '2026-07-01',
          'order_mode': 'DIRECT',
          'customer': {'account_name': longValues ? 'Central Building Materials and Hardware Supplies' : 'Acme Traders'},
          'customer_po_ref': 'PO-77',
          'status': 'DRAFT',
          'grand_total': longValues ? 1234567890.50 : 500.0,
          'currency': {'currency_id': 'USD'},
        }),
        SalesOrderHeader.fromJson(const {
          'order_no': 'SO-002',
          'order_date': '2026-07-02',
          'order_mode': 'AGAINST_QUOTATION',
          'source_quotation_no': 'SQ-002',
          'customer': {'account_name': 'Beta Corp'},
          'customer_po_ref': '',
          'status': 'APPROVED',
          'grand_total': 2000.0,
          'currency': {'currency_id': 'USD'},
        }),
      ];
      return orders
          .where((o) =>
              (call.namedArguments[#orderMode] == null || call.namedArguments[#orderMode] == o.orderMode) &&
              (call.namedArguments[#status] == null || call.namedArguments[#status] == o.status))
          .toList();
    });
  }

  testWidgets('touch cards align the status and mode under the amount', (t) async {
    t.view.devicePixelRatio = 1;
    // Ahem uses a full em per glyph. Leave room for the 12-character
    // amount in two columns and exercise the stacked layout separately.
    t.view.physicalSize = const Size(480, 956);
    addTearDown(t.view.reset);
    stubOrders();
    await pumpApp(t, const SalesOrderListScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    for (final (customer, amount, status, mode) in [
      ('Acme Traders', 'USD 500.00', 'Draft', 'Direct'),
      ('Beta Corp', 'USD 2,000.00', 'Approved', 'SQ-002'),
    ]) {
      final value = t.getRect(find.text(amount));
      final badge = t.getRect(find.text(status).last);
      final source = t.getRect(find.text(mode));
      expect(value.top, closeTo(t.getTopLeft(find.text(customer)).dy, 1));
      expect(badge.top, greaterThanOrEqualTo(value.bottom));
      expect(source.top, greaterThanOrEqualTo(value.bottom));
      expect(badge.left, greaterThan(t.getCenter(find.byType(SalesOrderListScreen)).dx));
      expect(source.right, closeTo(value.right, 1));
    }
  });

  testWidgets('wide currency amounts stay above the right-aligned mode on narrow phones', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 800);
    addTearDown(t.view.reset);
    stubOrders(longValues: true);
    await pumpApp(t, const SalesOrderListScreen(), overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    final value = t.getRect(find.text('USD 1,234,567,890.50'));
    expect(value.top, greaterThanOrEqualTo(t.getBottomLeft(find.text('PO · PO-77')).dy));
    expect(t.getTopRight(find.text('Direct')).dx, closeTo(value.right, 1));
    expect(t.getTopLeft(find.text('Draft').last).dy, greaterThanOrEqualTo(value.bottom));
    expect(t.takeException(), isNull);
  });

  testWidgets('phone list combines PO search, mode and status filters, with offline direct only', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 700);
    addTearDown(t.view.reset);
    stubOrders();
    await pumpApp(t, const SalesOrderListScreen(),
        overrides: overrides(), session: testSession(offlineMode: true));
    await t.pumpAndSettle();
    expect(find.text('Beta Corp'), findsOneWidget);
    await t.enterText(find.byKey(const Key('order_search')), 'po-77');
    await t.pumpAndSettle();
    expect(find.text('Acme Traders'), findsOneWidget);
    expect(find.text('Beta Corp'), findsNothing);
    await t.enterText(find.byKey(const Key('order_search')), '');
    await t.tap(find.byTooltip('Filter order mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Against quotation').last);
    await t.pumpAndSettle();
    expect(find.text('Acme Traders'), findsNothing);
    expect(find.text('Beta Corp'), findsOneWidget);
    await t.tap(find.text('Draft').first);
    await t.pumpAndSettle();
    expect(find.text('No matching orders'), findsOneWidget);
    await t.tap(find.byKey(const Key('new_order')));
    await t.pumpAndSettle();
    expect(find.text('Direct order'), findsOneWidget);
    expect(find.text('Against quotation'), findsNothing);
    expect(find.textContaining('Connect to the internet'), findsOneWidget);
  });

  testWidgets('renders a card per order once the page loads', (tester) async {
    stubOrders();
    await pumpApp(tester, const SalesOrderListScreen(), overrides: overrides(), session: testSession());
    await tester.pumpAndSettle();

    expect(find.text('SO-001'), findsOneWidget);
    expect(find.text('SO-002'), findsOneWidget);
    expect(find.text('Acme Traders'), findsOneWidget);
    expect(find.text('Beta Corp'), findsOneWidget);
    expect(find.text('Direct'), findsOneWidget);
    expect(find.text('Against SQ'), findsOneWidget);
    expect(find.text('Draft'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('From SQ-002'), findsOneWidget);
    expect(find.text('USD 500.00'), findsOneWidget);
    expect(find.text('USD 2,000.00'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('shows the empty state when the page loads with zero orders', (tester) async {
    when(() => mockRepo.listOrders(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
          status: any(named: 'status'),
          orderMode: any(named: 'orderMode'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) async => []);

    await pumpApp(tester, const SalesOrderListScreen(), overrides: overrides(), session: testSession());
    await tester.pumpAndSettle();

    expect(find.text('No sales orders found'), findsOneWidget);
  });

  // Like the Quotation screen, this screen builds '_error' inline
  // ('Could not load orders: $e') rather than through ErrorPresenter.format
  // — the raw exception text is genuinely what renders here.
  testWidgets('shows the load-error text when the repository throws', (tester) async {
    when(() => mockRepo.listOrders(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          search: any(named: 'search'),
          status: any(named: 'status'),
          orderMode: any(named: 'orderMode'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenThrow(Exception('connection refused'));

    await pumpApp(tester, const SalesOrderListScreen(), overrides: overrides(), session: testSession());
    await tester.pumpAndSettle();

    expect(find.text('Could not load orders: Exception: connection refused'), findsOneWidget);
  });
}
