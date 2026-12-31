import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/inventory/domain/repositories/department_consumption_area_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/department_consumption_area_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/department_consumption_area_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements DepartmentConsumptionAreaRepository {}

class _FakeMap extends Fake implements Map<String, dynamic> {}

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  late _MockRepo repo;
  late List<Map<String, dynamic>> saved;

  setUpAll(() => registerFallbackValue(_FakeMap()));

  setUp(() {
    repo = _MockRepo();
    saved = [];
    when(() => repo.getDepartments(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'd-kitchen', 'description': 'Kitchen'},
              {'id': 'd-office', 'description': 'Office'},
            ]);
    when(() => repo.getConsumptionAreas(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'a-prep', 'description': 'Food prep'},
              {'id': 'a-clean', 'description': 'Cleaning'},
              {'id': 'a-print', 'description': 'Printing'},
            ]);
    when(() => repo.getAllLinkedAreaIds(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => {'a-print'});
    when(() => repo.getLinksForDepartment(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            departmentId: any(named: 'departmentId')))
        .thenAnswer((_) async => []);
    when(() => repo.saveLink(payload: any(named: 'payload')))
        .thenAnswer((call) async => saved.add(call.namedArguments[#payload]));
  });

  List<Override> overrides() => [
        departmentConsumptionAreaRepositoryProvider.overrideWithValue(repo),
        accountsProvider.overrideWith((ref) async => [
              {'id': 'acc-1', 'account_code': '5100', 'account_name': 'Kitchen supplies'},
              {'id': 'acc-2', 'account_code': '5200', 'account_name': 'Cleaning expense'},
            ]),
        menuProvider.overrideWith((_) => [
              MenuModule(moduleCode: 'IN', moduleName: 'Inventory', serialNo: 1, groups: [
                MenuGroup(groupCode: 'S', groupName: 'Setup', serialNo: 1, features: [
                  MenuFeature.fromJson({
                    'feature_code': 'IN-DCA',
                    'feature_name': 'Consumption Area Setup',
                    'screen_name': RouteNames.departmentConsumptionAreas,
                    'add_allowed': true,
                    'edit_allowed': true,
                  }),
                ]),
              ]),
            ]),
      ];

  Future<void> choose(WidgetTester t, Key key, String option) async {
    await t.tap(find.byKey(key));
    await t.pumpAndSettle();
    await t.tap(find.text(option).last);
    await t.pumpAndSettle();
  }

  testWidgets('phone links a consumption area to an account and saves',
      (t) async {
    _phone(t);
    await pumpApp(t, const DepartmentConsumptionAreaScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('Kitchen'), findsOneWidget);
    expect(find.text('All saved'), findsOneWidget);

    await t.tap(find.byKey(const Key('area_add')));
    await t.pumpAndSettle();
    await choose(t, const ValueKey('area_area_0'), 'Food prep');
    await choose(t, const ValueKey('area_account_0'), '[5100] Kitchen supplies');
    expect(find.text('Not saved'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_areas')));
    await t.pumpAndSettle();
    expect(saved.single['department_id'], 'd-kitchen');
    expect(saved.single['consumption_area_id'], 'a-prep');
    expect(saved.single['account_id'], 'acc-1');
  });

  testWidgets(
      'an area chosen on one row, or linked elsewhere, is not offered again',
      (t) async {
    _phone(t);
    await pumpApp(t, const DepartmentConsumptionAreaScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('area_add')));
    await t.pumpAndSettle();
    await choose(t, const ValueKey('area_area_0'), 'Food prep');
    await t.tap(find.byKey(const Key('area_add')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('area_area_1')));
    await t.pumpAndSettle();
    expect(find.text('Cleaning'), findsOneWidget);
    // Food prep is taken by row 1, Printing by another department.
    expect(find.text('Printing'), findsNothing);
    expect(find.text('Food prep'), findsOneWidget); // only row 1's own value
  });

  testWidgets('switching department with unsaved changes asks first',
      (t) async {
    _phone(t);
    await pumpApp(t, const DepartmentConsumptionAreaScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('area_add')));
    await t.pumpAndSettle();
    await choose(t, const ValueKey('area_area_0'), 'Food prep');

    await choose(t, const Key('area_department'), 'Office');
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await t.tap(find.text('Keep editing'));
    await t.pumpAndSettle();
    expect(find.text('Kitchen'), findsOneWidget);
    expect(find.text('Food prep'), findsOneWidget);
    verify(() => repo.getLinksForDepartment(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        departmentId: any(named: 'departmentId'))).called(1);
  });

  testWidgets('a failed save reloads what the server holds', (t) async {
    _phone(t);
    when(() => repo.saveLink(payload: any(named: 'payload')))
        .thenThrow(Exception('duplicate'));
    await pumpApp(t, const DepartmentConsumptionAreaScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('area_add')));
    await t.pumpAndSettle();
    await choose(t, const ValueKey('area_area_0'), 'Food prep');
    await choose(t, const ValueKey('area_account_0'), '[5100] Kitchen supplies');
    await t.tap(find.byKey(const Key('save_areas')));
    await t.pumpAndSettle();

    expect(find.text('Check consumption areas'), findsOneWidget);
    verify(() => repo.getLinksForDepartment(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        departmentId: 'd-kitchen')).called(2);
  });
}
