import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/domain/repositories/opening_balance_repository.dart';
import 'package:sakal/features/master/presentation/providers/opening_balance_providers.dart';
import 'package:sakal/features/master/presentation/screens/opening_balance_entry_screen.dart';

import '../../test_helpers/fake_dio.dart';
import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

class _Repo implements OpeningBalanceRepository {
  var saves = 0;
  @override
  Future<List<Map<String, dynamic>>> getLines(
          {required String clientId, required String companyId, required String fyId, String? locationGroupId}) async =>
      [];
  @override
  Future<void> saveLines(
      {required String clientId,
      required String companyId,
      required String fyId,
      String? locationGroupId,
      required List<Map<String, dynamic>> lines,
      required String userId}) async {
    saves++;
  }
}

void main() {
  Future<_Repo> open(WidgetTester t, {bool edit = true, Size size = const Size(390, 844), double text = 1}) async {
    final repo = _Repo();
    phoneView(t, size: size, text: text);
    await pumpApp(t, const OpeningBalanceEntryScreen(),
        overrides: [
          openingBalanceRepositoryProvider.overrideWithValue(repo),
          touchMenu(RouteNames.openingBalances, add: edit, edit: edit),
          interLocationModelProvider.overrideWith((ref) async => 'SIMPLE'),
          locationGroupsProvider.overrideWith((ref) async => []),
          financialYearsProvider.overrideWith((ref) async => [
                {'id': 'fy1', 'fy_name': 'FY 2026', 'fy_start_date': '2026-01-01', 'fy_end_date': '2026-12-31'},
              ]),
          accountsProvider.overrideWith((ref) async => []),
        ],
        session: testSession());
    await settle(t);
    return repo;
  }

  testWidgets('the phone keeps Save in a sticky bar and explains an empty save', (t) async {
    final repo = await open(t);
    expect(find.byKey(const Key('master-save')), findsOneWidget);
    await tapOn(t, find.byKey(const Key('master-save')));
    expect(find.text('Add at least one account line.'), findsOneWidget);
    expect(repo.saves, 0);
  });

  testWidgets('read-only users get no Save bar', (t) async {
    await open(t, edit: false);
    expect(find.byKey(const Key('master-save')), findsNothing);
  });

  testWidgets('fits 320 wide with large text', (t) async {
    await open(t, size: const Size(320, 640), text: 1.4);
    expect(t.takeException(), isNull);
  });
}
