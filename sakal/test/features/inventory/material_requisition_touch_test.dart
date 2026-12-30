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
import 'package:sakal/features/inventory/data/models/material_requisition_model.dart';
import 'package:sakal/features/inventory/domain/repositories/material_requisition_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/material_requisition_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/material_requisition_entry_screen.dart';
import 'package:sakal/features/inventory/presentation/screens/material_requisition_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements MaterialRequisitionRepository {}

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
    when(() => repo.getLocationsForIssue(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]);
    when(() => repo.getDepartments(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'dept-001', 'description': 'Operations'},
            ]);
    when(() => repo.getConsumptionAreasForDepartment(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            departmentId: any(named: 'departmentId')))
        .thenAnswer((_) async => [
              {'id': 'area-001', 'description': 'Kitchen'},
            ]);
    when(() => repo.getUsersForAutocomplete(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'user-001', 'full_name': 'Jane Doe'},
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
          'uom': {'description': 'Piece'},
          if (scanned) ...{
            'matched_barcode': '00012',
            'matched_uom_id': 'box',
            'matched_uom_label': 'Box',
            'matched_uom_conversion_factor': 10,
          },
        },
        if (!scanned)
          {
            'id': 'prod-002',
            'product_code': 'BL',
            'product_name': 'Bleach',
            'base_uom_id': 'pc',
            'uom': {'description': 'Piece'},
          },
      ];
    });
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'MREQ-010');
    when(() => repo.cacheRequisitionLocally(
        effectiveRequisitionNo: any(named: 'effectiveRequisitionNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool approve = false}) => [
        accessibleLocationsProvider.overrideWith((ref) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]),
        materialRequisitionRepositoryProvider.overrideWithValue(repo),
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
                              'feature_code': 'IN-MRQ',
                              'feature_name': 'Material Requisition',
                              'screen_name': RouteNames.materialRequisitions,
                              'add_allowed': true,
                              'edit_allowed': true,
                              'approve_allowed': true,
                            }),
                          ]),
                    ]),
              ]),
      ];

  Future<void> search(WidgetTester t, String text, {bool scan = false}) async {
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

  testWidgets(
      'phone scan adds the pack unit, carries the department to the next item and saves',
      (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const MaterialRequisitionEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(enableBarcode: true));
    await t.pumpAndSettle();
    expect(find.text('Main Warehouse'), findsOneWidget);

    await search(t, '00012', scan: true);
    expect(find.text('Box · 10 base units · 00012'), findsOneWidget);
    await t.enterText(
        find.byKey(const ValueKey('requisition_pack_prod-001')), '2');
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('requisition_department_prod-001')));
    await t.pumpAndSettle();
    await t.tap(find.text('Operations').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('requisition_area_prod-001')));
    await t.pumpAndSettle();
    await t.tap(find.text('Kitchen').last);
    await t.pumpAndSettle();

    await search(t, 'Bleach');
    await t.tap(find.text('Bleach').last);
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const ValueKey('requisition_pack_prod-002')), '3');
    await t.pumpAndSettle();
    // The second item starts with the first item's department and area.
    expect(find.text('Kitchen'), findsNWidgets(2));

    await t.tap(find.byKey(const Key('save_requisition')));
    await t.pumpAndSettle();
    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        lines: captureAny(named: 'lines'),
        userId: any(named: 'userId'))).captured;
    final header = captured[0] as Map<String, dynamic>;
    final lines = captured[1] as List<Map<String, dynamic>>;
    expect(header['location_id'], 'loc-001');
    expect(lines.first['uom_id'], 'box');
    expect(lines.first['base_qty'], 20.0);
    expect(lines.first['barcode'], '00012');
    expect(lines.first['consumption_area_id'], 'area-001');
    expect(lines.last['product_id'], 'prod-002');
    expect(lines.last['department_id'], 'dept-001');
    expect(lines.last['consumption_area_id'], 'area-001');
  });

  testWidgets('phone blocks saving an item with no consumption area',
      (t) async {
    _phone(t);
    await pumpApp(t, const MaterialRequisitionEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await search(t, 'Soap');
    await t.tap(find.text('Soap').last);
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const ValueKey('requisition_pack_prod-001')), '1');
    await t.pumpAndSettle();
    expect(find.text('Choose department first'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_requisition')));
    await t.pumpAndSettle();
    expect(find.text('Check requisition'), findsOneWidget);
    expect(
        find.text(
            'Choose a department and consumption area for [SP] Soap.'),
        findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        userId: any(named: 'userId')));
  });

  testWidgets(
      'phone approval confirms the saved requisition and blocks unsaved edits',
      (t) async {
    _phone(t, const Size(320, 640));
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requisitionNo: any(named: 'requisitionNo'),
            requisitionDate: any(named: 'requisitionDate')))
        .thenAnswer((_) async => {
              'requisition_no': 'MREQ-001',
              'requisition_date': '2026-07-05',
              'status': 'DRAFT',
              'location_id': 'loc-001',
              'requested_by': 'Jane Doe',
              'reason': 'Kitchen restock',
            });
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requisitionNo: any(named: 'requisitionNo'),
            requisitionDate: any(named: 'requisitionDate')))
        .thenAnswer((_) async => [
              {
                'serial_no': 1,
                'product_id': 'prod-001',
                'product': {'product_code': 'SP', 'product_name': 'Soap'},
                'uom_id': 'pc',
                'uom': {'description': 'Piece'},
                'uom_conversion_factor': 1,
                'qty_pack': 4,
                'qty_loose': 0,
                'department_id': 'dept-001',
                'consumption_area_id': 'area-001',
                'remarks': '',
              },
            ]);
    await pumpApp(
        t,
        const MaterialRequisitionEntryScreen(
            editRequisitionNo: 'MREQ-001', editRequisitionDate: '2026-07-05'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();
    expect(find.text('Kitchen'), findsOneWidget);

    await t.tap(find.byKey(const Key('approve_requisition')));
    await t.pumpAndSettle();
    expect(find.text('Approve requisition'), findsOneWidget);
    expect(find.text('Jane Doe'), findsWidgets);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await t.enterText(
        find.byKey(const ValueKey('requisition_pack_prod-001')), '5');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('approve_requisition')));
    await t.pumpAndSettle();
    expect(find.text('Save your changes before approving this requisition.'),
        findsOneWidget);
    verifyNever(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        requisitionNo: any(named: 'requisitionNo'),
        requisitionDate: any(named: 'requisitionDate'),
        approvedBy: any(named: 'approvedBy')));
  });

  testWidgets('phone list shows requisition cards and searches the reason',
      (t) async {
    _phone(t);
    when(() => repo.listRequisitions(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status')))
        .thenAnswer((_) async => [
              MaterialRequisitionHeader.fromJson({
                'requisition_no': 'MREQ-001',
                'requisition_date': '2026-07-05',
                'requested_by': 'Jane Doe',
                'reason': 'Kitchen restock',
                'location_id': 'loc-001',
                'status': 'PARTIALLY_ISSUED',
                'location': {'location_name': 'Main Warehouse'},
              }),
            ]);
    await pumpApp(t, const MaterialRequisitionListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('MREQ-001'), findsOneWidget);
    expect(find.text('Jane Doe · Kitchen restock'), findsOneWidget);
    expect(find.text('Partially Issued'), findsOneWidget);
    expect(find.text('1 requisition loaded'), findsOneWidget);

    await t.enterText(find.byKey(const Key('requisition_search')), 'restock');
    await t.pumpAndSettle();
    expect(find.text('MREQ-001'), findsOneWidget);
    await t.enterText(find.byKey(const Key('requisition_search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No matching requisitions'), findsOneWidget);
  });
}
