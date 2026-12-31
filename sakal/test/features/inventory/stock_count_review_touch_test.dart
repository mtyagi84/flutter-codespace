import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/inventory/data/models/stock_count_review_model.dart';
import 'package:sakal/features/inventory/domain/repositories/stock_count_review_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/stock_count_review_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_count_review_entry_screen.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_count_review_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements StockCountReviewRepository {}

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

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getLocations(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]);
    when(() => repo.getReasons(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'r-count', 'description': 'Physical Count Variance'},
              {'id': 'r-damage', 'description': 'Damaged'},
            ]);
    when(() => repo.getUsers(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getSubmittedCounts(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            locationId: any(named: 'locationId'),
            currentReviewNo: any(named: 'currentReviewNo')))
        .thenAnswer((_) async => [
              {'count_no': 'CNT-001', 'count_date': '2026-07-01', 'remarks': 'Aisle 1'},
              {'count_no': 'CNT-002', 'count_date': '2026-07-02', 'remarks': ''},
            ]);
    when(() => repo.getCountLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            countNo: any(named: 'countNo'),
            countDate: any(named: 'countDate')))
        .thenAnswer((_) async => [
              {'product_id': 'p-rice', 'counted_base_qty': 5},
            ]);
    when(() => repo.save(
        header: any(named: 'header'),
        sourceRefs: any(named: 'sourceRefs'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'CNR-010');
    when(() => repo.computeVariance(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            reviewNo: any(named: 'reviewNo'),
            reviewDate: any(named: 'reviewDate')))
        .thenAnswer((_) async => [
              {
                'product_id': 'p-rice',
                'product_code': 'RC',
                'product_name': 'Rice',
                'counted_qty': 5,
                'system_qty': 2,
                'variance_qty': 3,
                'adjust_flag': '+',
              },
              {
                'product_id': 'p-sugar',
                'product_code': 'SG',
                'product_name': 'Sugar',
                'counted_qty': 1,
                'system_qty': 3,
                'variance_qty': -2,
                'adjust_flag': '-',
              },
              {
                'product_id': 'p-salt',
                'product_code': 'ST',
                'product_name': 'Salt',
                'counted_qty': 4,
                'system_qty': 4,
                'variance_qty': 0,
                'adjust_flag': null,
              },
              {
                'product_id': 'p-phone',
                'product_code': 'PH',
                'product_name': 'Phone',
                'serial_no': 'X9',
                'is_unknown_serial': true,
              },
            ]);
  });

  List<Override> overrides({bool approve = false, bool edit = true}) => [
        accessibleLocationsProvider.overrideWith((ref) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]),
        stockCountReviewRepositoryProvider.overrideWithValue(repo),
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
                              'feature_code': 'IN-CNR',
                              'feature_name': 'Stock Count Review',
                              'screen_name': RouteNames.stockCountReview,
                              'add_allowed': edit,
                              'edit_allowed': edit,
                              'approve_allowed': true,
                            }),
                          ]),
                    ]),
              ]),
      ];

  testWidgets('phone review compares chosen counts and lists the differences',
      (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const StockCountReviewEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Physical Count Variance'), findsOneWidget);
    expect(find.text('Choose the submitted counts to compare with system stock.'),
        findsOneWidget);

    await t.tap(find.byKey(const ValueKey('review_count_CNT-001')));
    await t.pumpAndSettle();
    final refs = verify(() => repo.save(
        header: any(named: 'header'),
        sourceRefs: captureAny(named: 'sourceRefs'),
        userId: any(named: 'userId'))).captured.single as List;
    expect(refs.single['source_count_no'], 'CNT-001');

    // Up 1 · Down 1 · Matched 1 · Unknown 1.
    final summary = find.byKey(const Key('review_summary'));
    expect(find.descendant(of: summary, matching: find.text('1')), findsNWidgets(4));
    expect(find.text('1 unknown serial number'), findsOneWidget);
    await t.scrollUntilVisible(find.text('[RC] Rice'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('+3'), findsOneWidget);
    await t.tap(find.text('[RC] Rice'));
    await t.pumpAndSettle();
    expect(find.text('Found in CNT-001 · 5'), findsOneWidget);
    await t.scrollUntilVisible(find.text('[SG] Sugar'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('−2'), findsOneWidget);
    expect(find.text('[ST] Salt'), findsNothing);
  });

  testWidgets('phone cannot start a second save while the first is running',
      (t) async {
    _phone(t);
    final pending = Completer<String>();
    when(() => repo.save(
        header: any(named: 'header'),
        sourceRefs: any(named: 'sourceRefs'),
        userId: any(named: 'userId'))).thenAnswer((_) => pending.future);
    await pumpApp(t, const StockCountReviewEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('review_count_CNT-001')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('review_count_CNT-002')),
        warnIfMissed: false);
    await t.pump();
    verify(() => repo.save(
        header: any(named: 'header'),
        sourceRefs: any(named: 'sourceRefs'),
        userId: any(named: 'userId'))).called(1);

    pending.complete('CNR-010');
    await t.pumpAndSettle();
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        sourceRefs: any(named: 'sourceRefs'),
        userId: any(named: 'userId')));
  });

  testWidgets(
      'phone approval saves the chosen reason first, then shows the adjustment',
      (t) async {
    _phone(t, const Size(320, 640));
    var approved = false;
    // Saving an existing review keeps its number.
    when(() => repo.save(
        header: any(named: 'header'),
        sourceRefs: any(named: 'sourceRefs'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'CNR-001');
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            reviewNo: any(named: 'reviewNo'),
            reviewDate: any(named: 'reviewDate')))
        .thenAnswer((_) async => {
              'review_no': 'CNR-001',
              'review_date': '2026-07-05',
              'as_of_date': '2026-07-05',
              'status': approved ? 'APPROVED' : 'DRAFT',
              'location_id': 'loc-001',
              'reason_id': approved ? 'r-damage' : 'r-count',
              'remarks': '',
              'posted_adjustment_no': approved ? 'ADJ-077' : null,
            });
    when(() => repo.getSources(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            reviewNo: any(named: 'reviewNo'),
            reviewDate: any(named: 'reviewDate')))
        .thenAnswer((_) async => [
              {'source_count_no': 'CNT-001', 'source_count_date': '2026-07-01'},
            ]);
    when(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        reviewNo: any(named: 'reviewNo'),
        reviewDate: any(named: 'reviewDate'),
        approvedBy: any(named: 'approvedBy'))).thenAnswer((_) async {
      approved = true;
      return 'ADJ-077';
    });
    await pumpApp(
        t,
        const StockCountReviewEntryScreen(
            editReviewNo: 'CNR-001', editReviewDate: '2026-07-05'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('review_reason')));
    await t.pumpAndSettle();
    await t.tap(find.text('Damaged').last);
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('approve_review')));
    await t.pumpAndSettle();
    expect(find.text('Approve count review'), findsOneWidget);
    expect(find.text('1 up · 1 down'), findsOneWidget);
    expect(find.textContaining('1 unknown serial number is skipped'), findsOneWidget);
    await t.tap(find.text('Approve review'));
    await t.pumpAndSettle();

    final header = verify(() => repo.save(
        header: captureAny(named: 'header'),
        sourceRefs: any(named: 'sourceRefs'),
        userId: any(named: 'userId'))).captured.single as Map<String, dynamic>;
    expect(header['reason_id'], 'r-damage');
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        reviewNo: 'CNR-001',
        reviewDate: any(named: 'reviewDate'),
        approvedBy: any(named: 'approvedBy'))).called(1);
    expect(find.byKey(const Key('approve_review')), findsNothing);
    await t.scrollUntilVisible(find.text('Review details'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('ADJ-077'), findsOneWidget);
  });

  testWidgets('phone explains that a review needs a connection', (t) async {
    _phone(t);
    await pumpApp(t, const StockCountReviewEntryScreen(),
        overrides: overrides(), session: testSession(offlineMode: true));
    await t.pumpAndSettle();
    expect(find.textContaining('needs a connection'), findsOneWidget);
    expect(find.byKey(const Key('save_review')), findsNothing);
  });

  testWidgets('phone list shows review cards with the posted adjustment',
      (t) async {
    _phone(t);
    when(() => repo.listReviews(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status')))
        .thenAnswer((_) async => [
              StockCountReviewHeader.fromJson({
                'review_no': 'CNR-001',
                'review_date': '2026-07-05',
                'location_id': 'loc-001',
                'status': 'APPROVED',
                'posted_adjustment_no': 'ADJ-077',
                'location': {'location_name': 'Main Warehouse'},
              }),
            ]);
    await pumpApp(t, const StockCountReviewListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('CNR-001'), findsOneWidget);
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Adjustment ADJ-077'), findsOneWidget);
    expect(find.text('1 review loaded'), findsOneWidget);

    await t.enterText(find.byKey(const Key('review_search')), 'adj-077');
    await t.pumpAndSettle();
    expect(find.text('CNR-001'), findsOneWidget);
    await t.enterText(find.byKey(const Key('review_search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No matching reviews'), findsOneWidget);
  });

  // Review 2026-12-31, finding 03.
  testWidgets('a user who may approve but not edit approves the saved review',
      (t) async {
    _phone(t);
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            reviewNo: any(named: 'reviewNo'),
            reviewDate: any(named: 'reviewDate')))
        .thenAnswer((_) async => {
              'review_no': 'CNR-001',
              'review_date': '2026-07-05',
              'as_of_date': '2026-07-05',
              'status': 'DRAFT',
              'location_id': 'loc-001',
              'reason_id': 'r-count',
              'remarks': '',
            });
    when(() => repo.getSources(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            reviewNo: any(named: 'reviewNo'),
            reviewDate: any(named: 'reviewDate')))
        .thenAnswer((_) async => [
              {'source_count_no': 'CNT-001', 'source_count_date': '2026-07-01'},
            ]);
    when(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        reviewNo: any(named: 'reviewNo'),
        reviewDate: any(named: 'reviewDate'),
        approvedBy: any(named: 'approvedBy'))).thenAnswer((_) async => 'ADJ-1');
    await pumpApp(
        t,
        const StockCountReviewEntryScreen(
            editReviewNo: 'CNR-001', editReviewDate: '2026-07-05'),
        overrides: overrides(approve: true, edit: false),
        session: testSession());
    await t.pumpAndSettle();
    expect(find.byKey(const Key('save_review')), findsNothing);

    await t.tap(find.byKey(const Key('approve_review')));
    await t.pumpAndSettle();
    await t.tap(find.text('Approve review'));
    await t.pumpAndSettle();
    verify(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        reviewNo: 'CNR-001',
        reviewDate: any(named: 'reviewDate'),
        approvedBy: any(named: 'approvedBy'))).called(1);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        sourceRefs: any(named: 'sourceRefs'),
        userId: any(named: 'userId')));
  });
}
