import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/data/models/common_master_model.dart';
import 'package:sakal/features/master/data/models/common_master_type_model.dart';
import 'package:sakal/features/master/domain/repositories/common_masters_repository.dart';
import 'package:sakal/features/master/presentation/providers/common_masters_providers.dart';
import 'package:sakal/features/master/presentation/screens/common_masters_screen.dart';

import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

CommonMasterModel _m(String id, String type, String desc, {bool active = true, String? short}) =>
    CommonMasterModel(
        id: id,
        clientId: 'client-001',
        companyId: 'company-001',
        typeId: type,
        description: desc,
        shortName: short,
        sortOrder: 1,
        isActive: active,
        isDeleted: false);

class _Repo implements CommonMastersRepository {
  List<CommonMasterTypeModel> types = const [
    CommonMasterTypeModel(id: 't-brand', typeKey: 'BRAND', typeName: 'Brand', isActive: true),
    CommonMasterTypeModel(id: 't-color', typeKey: 'COLOR', typeName: 'Color', isActive: true),
  ];
  final data = <String, List<CommonMasterModel>>{
    't-brand': [_m('b1', 't-brand', 'Nido', short: 'NID'), _m('b2', 't-brand', 'Old Brand', active: false)],
    't-color': [_m('c1', 't-color', 'Red')],
  };
  final saved = <Map<String, dynamic>>[];
  Object? saveError;
  final gates = <String, Completer<void>>{};

  @override
  Future<List<CommonMasterTypeModel>> getTypes() async => types;

  @override
  Future<List<CommonMasterModel>> getMasters(
      {required String clientId,
      required String companyId,
      required String typeId,
      String? search,
      int limit = 50,
      int offset = 0}) async {
    await gates[typeId]?.future;
    final rows = data[typeId] ?? [];
    return search == null ? rows : rows.where((r) => r.description.toLowerCase().contains(search.toLowerCase())).toList();
  }

  @override
  Future<void> saveMaster(Map<String, dynamic> payload) async {
    if (saveError != null) throw saveError!;
    saved.add(payload);
  }

  @override
  Future<void> softDelete({required String id, required String userId}) async {}
}

Future<void> _settle(WidgetTester t, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  Future<_Repo> open(WidgetTester t,
      {_Repo? repo, bool edit = true, Size size = const Size(390, 844), double text = 1}) async {
    final r = repo ?? _Repo();
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(t, const CommonMastersScreen(),
        overrides: [
          commonMastersRepositoryProvider.overrideWithValue(r),
          touchMenu(RouteNames.commonMasters, add: edit, edit: edit),
        ],
        session: testSession());
    await _settle(t);
    return r;
  }

  Future<void> pickType(WidgetTester t, String name) async {
    await t.tap(find.byKey(const Key('common_masters_type')));
    await _settle(t);
    await t.tap(find.text(name).last);
    await _settle(t);
  }

  testWidgets('lists the first type and switches to another', (t) async {
    await open(t);
    expect(find.text('Nido'), findsOneWidget);
    expect(find.text('Inactive'), findsOneWidget);
    expect(find.text('Add brand'), findsOneWidget);
    await pickType(t, 'Color');
    expect(find.text('Red'), findsOneWidget);
    expect(find.text('Nido'), findsNothing);
    expect(find.text('Add color'), findsOneWidget);
  });

  testWidgets('a slow reply for the previous type never replaces the new one', (t) async {
    final repo = _Repo();
    await open(t, repo: repo);
    repo.gates['t-brand'] = Completer<void>();
    await t.enterText(find.byKey(const Key('common_masters_search')), 'd');
    await t.pump(const Duration(milliseconds: 400));
    await pickType(t, 'Color');
    expect(find.text('Red'), findsOneWidget);
    repo.gates['t-brand']!.complete();
    await _settle(t);
    expect(find.text('Red'), findsOneWidget);
    expect(find.text('Nido'), findsNothing);
  });

  testWidgets('adds a record for the chosen type from the sheet', (t) async {
    final repo = await open(t);
    await pickType(t, 'Color');
    await t.tap(find.byKey(const Key('common_masters_new')));
    await _settle(t);
    await t.enterText(find.byKey(const Key('common_master_description')), 'Blue');
    await t.enterText(find.byKey(const Key('common_master_short')), 'BLU');
    await t.tap(find.byKey(const Key('common_master_save')));
    await _settle(t);
    expect(repo.saved.single['type_id'], 't-color');
    expect(repo.saved.single['description'], 'Blue');
    expect(repo.saved.single['short_name'], 'BLU');
    expect(find.text('Blue added.'), findsOneWidget);
  });

  testWidgets('a failed save keeps the sheet open with what was typed', (t) async {
    final repo = _Repo()..saveError = Exception('duplicate key value');
    await open(t, repo: repo);
    await t.tap(find.text('Nido'));
    await _settle(t);
    await t.enterText(find.byKey(const Key('common_master_description')), 'Nido Gold');
    await t.tap(find.byKey(const Key('common_master_save')));
    await _settle(t);
    expect(find.byKey(const Key('common_master_save')), findsOneWidget);
    expect(find.text('Nido Gold'), findsOneWidget);
    expect(find.textContaining('update this record'), findsOneWidget);
  });

  testWidgets('read-only users can open a record but not add or save', (t) async {
    await open(t, edit: false);
    expect(find.byKey(const Key('common_masters_new')), findsNothing);
    await t.tap(find.text('Nido'));
    await _settle(t);
    expect(find.byKey(const Key('common_master_save')), findsNothing);
    expect(find.text('You can view this record but not change it.'), findsOneWidget);
  });

  testWidgets('no master types explains what to do', (t) async {
    await open(t, repo: _Repo()..types = const []);
    expect(find.textContaining('No master types are set up'), findsOneWidget);
  });

  testWidgets('fits 320 wide with large text', (t) async {
    await open(t, size: const Size(320, 640), text: 1.4);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Nido'));
    await _settle(t);
    expect(t.takeException(), isNull);
  });
}
