import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/features/inventory/data/models/material_issue_model.dart';
import 'package:sakal/features/inventory/domain/repositories/material_issue_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/material_issue_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/material_issue_entry_screen.dart';
import 'package:sakal/features/inventory/presentation/screens/material_issue_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements MaterialIssueRepository {}

class _FakeMap extends Fake implements Map<String, dynamic> {}

class _FakeMapList extends Fake implements List<Map<String, dynamic>> {}

void _phone(WidgetTester t, [Size size = const Size(390, 844)]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Map<String, dynamic> _requisitionLine({String tracking = 'NONE'}) => {
      'serial_no': 1,
      'base_qty': 30,
      'issued_qty': 0,
      'product_id': 'prod-001',
      'product': {
        'product_code': 'SP',
        'product_name': 'Soap',
        'tracking_type': tracking
      },
      'uom_id': 'ctn',
      'uom': {'description': 'Carton'},
      'uom_conversion_factor': 12,
      'department_id': 'dept-001',
      'department': {'description': 'Operations'},
      'consumption_area_id': 'area-001',
      'area': {'description': 'Kitchen'},
      'barcode': '600100',
    };

void main() {
  late _MockRepo repo;

  setUpAll(() {
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeMapList());
  });

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getUsersForAutocomplete(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getFulfillableRequisitions(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            locationId: any(named: 'locationId')))
        .thenAnswer((_) async => [
              {
                'requisition_no': 'MREQ-001',
                'requisition_date': '2026-07-01',
                'requested_by': 'Jane Doe',
                'status': 'APPROVED',
              },
            ]);
    when(() => repo.getRequisitionLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requisitionNo: any(named: 'requisitionNo'),
            requisitionDate: any(named: 'requisitionDate')))
        .thenAnswer((_) async => [_requisitionLine()]);
    when(() => repo.getPostedVouchers(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        issueNo: any(named: 'issueNo'))).thenAnswer((_) async => []);
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'MISS-010');
    when(() => repo.cacheIssueLocally(
        effectiveIssueNo: any(named: 'effectiveIssueNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool approve = false}) => [
        accessibleLocationsProvider.overrideWith((ref) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]),
        materialIssueRepositoryProvider.overrideWithValue(repo),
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
                              'feature_code': 'IN-MIS',
                              'feature_name': 'Material Issue',
                              'screen_name': RouteNames.materialIssues,
                              'add_allowed': true,
                              'edit_allowed': true,
                              'approve_allowed': true,
                            }),
                          ]),
                    ]),
              ]),
      ];

  void stubSavedIssue(String status) {
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            issueNo: any(named: 'issueNo'),
            issueDate: any(named: 'issueDate')))
        .thenAnswer((_) async => {
              'issue_no': 'MISS-001',
              'issue_date': '2026-07-05',
              'status': status,
              'location_id': 'loc-001',
              'location': {'location_name': 'Main Warehouse'},
              'remarks': '',
            });
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            issueNo: any(named: 'issueNo'),
            issueDate: any(named: 'issueDate')))
        .thenAnswer((_) async => [
              {
                'serial_no': 1,
                'source_requisition_no': 'MREQ-001',
                'source_requisition_date': '2026-07-01',
                'source_requisition_line_serial': 1,
                'product_id': 'prod-001',
                'product': {
                  'product_code': 'SP',
                  'product_name': 'Soap',
                  'tracking_type': 'BATCH'
                },
                'uom_id': 'pc',
                'uom': {'description': 'Piece'},
                'uom_conversion_factor': 1,
                'qty_pack': 4,
                'qty_loose': 0,
                'base_qty': 4,
                'department_id': 'dept-001',
                'department': {'description': 'Operations'},
                'consumption_area_id': 'area-001',
                'area': {'description': 'Kitchen'},
                'barcode': null,
                'batches': [
                  {'line_serial': 1, 'batch_no': 'B1', 'base_qty': 4},
                ],
                'serials': [],
              },
            ]);
    when(() => repo.getAvailableBatches(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            locationId: any(named: 'locationId'),
            productId: any(named: 'productId')))
        .thenAnswer((_) async => [
              {'batch_no': 'B1', 'expiry_date': '2027-01-31', 'balance': 8},
              {'batch_no': 'B2', 'expiry_date': '2027-03-31', 'balance': 5},
            ]);
  }

  testWidgets(
      'phone picks a requisition, splits cartons and loose, and saves the issue',
      (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const MaterialIssueEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Items · 0'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('issue_requisition_MREQ-001')));
    await t.pumpAndSettle();
    expect(find.text('Items · 1'), findsOneWidget);
    expect(find.text('Operations / Kitchen'), findsOneWidget);
    expect(find.text('Still needed · 30 base units'), findsOneWidget);
    // 30 pieces at 12 per carton = 2 cartons + 6 loose — never 30 cartons.
    expect(find.text('2.00'), findsOneWidget);
    expect(find.text('6.00'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_issue')));
    await t.pumpAndSettle();
    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        lines: captureAny(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).captured;
    final line = (captured[1] as List<Map<String, dynamic>>).single;
    expect((captured[0] as Map<String, dynamic>)['location_id'], 'loc-001');
    expect(line['source_requisition_no'], 'MREQ-001');
    expect(line['qty_pack'], 2.0);
    expect(line['qty_loose'], 6.0);
    expect(line['base_qty'], 30.0);
    expect(line['barcode'], '600100');
  });

  testWidgets(
      'phone reopens a draft with its saved lines and batch allocation',
      (t) async {
    _phone(t, const Size(320, 640));
    stubSavedIssue('DRAFT');
    await pumpApp(
        t,
        const MaterialIssueEntryScreen(
            editIssueNo: 'MISS-001', editIssueDate: '2026-07-05'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();

    expect(find.text('[SP] Soap'), findsOneWidget);
    expect(find.text('Items · 1'), findsOneWidget);
    // The requisition has 30 still to issue; this draft issues 4 from B1.
    expect(find.text('Still needed · 30 base units'), findsOneWidget);
    expect(find.text('4 of 4'), findsOneWidget);
    expect(find.text('B2 · Expires 2027-03-31'), findsOneWidget);

    await t.tap(find.byKey(const Key('approve_issue')));
    await t.pumpAndSettle();
    expect(find.text('Approve issue'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('save_issue')));
    await t.pumpAndSettle();
    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        lines: any(named: 'lines'),
        batches: captureAny(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).captured;
    expect((captured[0] as Map<String, dynamic>)['issue_no'], 'MISS-001');
    final batches = captured[1] as List<Map<String, dynamic>>;
    expect(batches.single['batch_no'], 'B1');
    expect(batches.single['base_qty'], 4.0);
  });

  testWidgets('phone shows an approved issue read-only with its batches',
      (t) async {
    _phone(t);
    stubSavedIssue('APPROVED');
    await pumpApp(
        t,
        const MaterialIssueEntryScreen(
            editIssueNo: 'MISS-001', editIssueDate: '2026-07-05'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();

    expect(find.text('[SP] Soap'), findsOneWidget);
    expect(find.text('MREQ-001'), findsOneWidget);
    expect(find.text('4 of 4'), findsOneWidget);
    expect(find.byKey(const Key('save_issue')), findsNothing);
    expect(find.byKey(const Key('approve_issue')), findsNothing);
    verifyNever(() => repo.getAvailableBatches(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: any(named: 'locationId'),
        productId: any(named: 'productId')));
  });

  testWidgets('phone list shows issue cards with location and status',
      (t) async {
    _phone(t);
    when(() => repo.listIssues(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status')))
        .thenAnswer((_) async => [
              MaterialIssueHeader.fromJson({
                'issue_no': 'MISS-001',
                'issue_date': '2026-07-05',
                'location_id': 'loc-001',
                'status': 'DRAFT',
                'location': {'location_name': 'Main Warehouse'},
              }),
            ]);
    await pumpApp(t, const MaterialIssueListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('MISS-001'), findsOneWidget);
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Draft'), findsWidgets);
    expect(find.text('1 issue loaded'), findsOneWidget);

    await t.enterText(find.byKey(const Key('issue_search')), 'warehouse');
    await t.pumpAndSettle();
    expect(find.text('MISS-001'), findsOneWidget);
    await t.enterText(find.byKey(const Key('issue_search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No matching issues'), findsOneWidget);
  });

  // Review 2026-12-31, finding 01.
  testWidgets('pack-only issue of 13 units at 12 per carton saves 13',
      (t) async {
    _phone(t);
    when(() => repo.getRequisitionLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requisitionNo: any(named: 'requisitionNo'),
            requisitionDate: any(named: 'requisitionDate')))
        .thenAnswer((_) async => [
              {..._requisitionLine(), 'base_qty': 13},
            ]);
    await pumpApp(t, const MaterialIssueEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(qtyEntryMode: 'PACK_ONLY'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('issue_requisition_MREQ-001')));
    await t.pumpAndSettle();
    expect(find.text('1.08'), findsOneWidget);
    await t.tap(find.byKey(const Key('save_issue')));
    await t.pumpAndSettle();
    final line = (verify(() => repo.save(
            header: any(named: 'header'),
            lines: captureAny(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            userId: any(named: 'userId'))).captured.single as List).single;
    expect(line['base_qty'], 13.0);
  });

  // Review 2026-12-31, finding 06.
  testWidgets('a draft allocating more than a batch holds cannot be saved',
      (t) async {
    _phone(t);
    stubSavedIssue('DRAFT');
    when(() => repo.getAvailableBatches(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            locationId: any(named: 'locationId'),
            productId: any(named: 'productId')))
        .thenAnswer((_) async => [
              {'batch_no': 'B1', 'expiry_date': '2027-01-31', 'balance': 1},
            ]);
    await pumpApp(
        t,
        const MaterialIssueEntryScreen(
            editIssueNo: 'MISS-001', editIssueDate: '2026-07-05'),
        overrides: overrides(),
        session: testSession());
    await t.pumpAndSettle();
    expect(find.text('Only 1 in stock'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_issue')));
    await t.pumpAndSettle();
    expect(find.textContaining('Only 1.00 of batch B1'), findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId')));
  });
}
