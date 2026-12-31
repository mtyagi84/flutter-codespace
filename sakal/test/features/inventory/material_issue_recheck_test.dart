import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/features/inventory/domain/repositories/material_issue_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/material_issue_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/material_issue_entry_screen.dart';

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

class QueueSpy extends SyncEngine {
  QueueSpy() : super(null);
  int calls = 0;
  @override
  Future<String> queueDraft(
      {required String documentType,
      required String numberField,
      required String endpoint,
      required Map<String, dynamic> payload,
      required Future<void> Function(String) cache}) async {
    calls++;
    return 'LOCAL-001-ab12cd';
  }
}

void main() {
  late QueueSpy spy;
  late _MockRepo repo;

  setUpAll(() {
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeMapList());
  });

  setUp(() {
    repo = _MockRepo();
    spy = QueueSpy();
    when(() => repo.getUsersForAutocomplete(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() =>
        repo.getFulfillableRequisitions(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            locationId: any(named: 'locationId'))).thenAnswer((_) async => [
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
        syncEngineProvider.overrideWithValue(spy),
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

  void stubSavedIssue(String status, {String no = 'MISS-001'}) {
    when(() =>
        repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            issueNo: any(named: 'issueNo'),
            issueDate: any(named: 'issueDate'))).thenAnswer((_) async => {
          'issue_no': no,
          'issue_date': '2026-07-05',
          'status': status,
          'location_id': 'loc-001',
          'location': {'location_name': 'Main Warehouse'},
          'remarks': '',
        });
    when(() =>
        repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            issueNo: any(named: 'issueNo'),
            issueDate: any(named: 'issueDate'))).thenAnswer((_) async => [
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
    when(() =>
        repo.getAvailableBatches(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            locationId: any(named: 'locationId'),
            productId: any(named: 'productId'))).thenAnswer((_) async => [
          {'batch_no': 'B1', 'expiry_date': '2027-01-31', 'balance': 1},
          {'batch_no': 'B2', 'expiry_date': '2027-03-31', 'balance': 5},
        ]);
  }

  testWidgets(
      'known batch shortage prevents direct approval of an existing draft',
      (t) async {
    _phone(t, const Size(390, 844));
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

    expect(find.text('Only 1 in stock'), findsOneWidget);
    var attempted = false;
    when(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        issueNo: any(named: 'issueNo'),
        issueDate: any(named: 'issueDate'),
        approvedBy: any(named: 'approvedBy'))).thenAnswer((_) async {
      attempted = true;
      throw Exception('test server refuses batch shortage');
    });
    await t.tap(find.byKey(const Key('approve_issue')));
    await t.pumpAndSettle();
    if (find.text('Approve issue').evaluate().isNotEmpty) {
      await t.ensureVisible(find.text('Approve issue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Approve issue'));
      await t.pumpAndSettle();
    }

    expect(attempted, isFalse,
        reason: 'Check known batch shortages before sending approval.');
  });
  testWidgets(
      'offline re-save keeps the pending draft when no balance was fetched',
      (t) async {
    _phone(t, const Size(390, 844));
    const id = 'LOCAL-001-ab12cd';
    stubSavedIssue('DRAFT', no: id);
    await pumpApp(
        t,
        const MaterialIssueEntryScreen(
            editIssueNo: id, editIssueDate: '2026-07-05'),
        overrides: overrides(approve: true),
        session: testSession(offlineMode: true));
    await t.pumpAndSettle();
    expect(find.text('[SP] Soap'), findsOneWidget);
    await t.tap(find.byKey(const Key('save_issue')));
    await t.pumpAndSettle();
    expect(find.textContaining('Only 0.00 of batch B1'), findsNothing,
        reason: 'An unknown balance cannot establish zero on hand.');
    expect(spy.calls, 1);
  });
}
