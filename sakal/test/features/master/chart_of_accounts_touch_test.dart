import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/presentation/screens/chart_of_accounts_screen.dart';

import '../../test_helpers/fake_dio.dart';
import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

Map<String, dynamic> _acc(String id, String code, String name, {String? parent, bool posting = false, String nature = 'General'}) => {
      'id': id, 'client_id': 'client-001', 'company_id': 'company-001', 'account_code': code, 'account_name': name,
      'parent_id': parent, 'posting_allowed': posting, 'account_nature': nature, 'is_active': true,
    };

void main() {
  late FakeDio dio;

  Future<void> open(WidgetTester t, List<Map<String, dynamic>> accounts) async {
    dio = installFakeDio((o) {
      if (o.path == '/rim_accounts' && o.method == 'GET') {
        final offset = int.parse('${o.queryParameters['offset'] ?? 0}');
        final limit = int.parse('${o.queryParameters['limit'] ?? 1000}');
        return accounts.skip(offset).take(limit).toList();
      }
      return null;
    });
    phoneView(t);
    await pumpApp(t, const ChartOfAccountsScreen(),
        overrides: [
          touchMenu(RouteNames.chartOfAccounts),
          currenciesProvider.overrideWith((ref) async => []),
          countriesProvider.overrideWith((ref) async => []),
          taxGroupsProvider.overrideWith((ref) async => []),
        ],
        session: testSession());
    await settle(t);
  }

  final base = [
    _acc('g1', '4', 'Third parties'),
    _acc('g2', '41', 'Customers', parent: 'g1', nature: 'Customer'),
    _acc('l1', '411001', 'Kivu Traders', parent: 'g2', posting: true, nature: 'Customer'),
  ];

  testWidgets('loads every account, not just the first page', (t) async {
    final many = [
      ...base,
      for (var i = 0; i < 1200; i++) _acc('c$i', '4110${i + 100}', 'Customer $i', parent: 'g2', posting: true, nature: 'Customer'),
    ];
    await open(t, many);
    // Large replies are decoded on a background isolate, in real time.
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await settle(t);
    }
    expect(dio.calls('GET', '/rim_accounts'), hasLength(2));
    await t.enterText(find.byKey(const Key('master-search')), 'Customer 1199');
    await settle(t);
    expect(find.byKey(const ValueKey('coa_c1199')), findsOneWidget);
  });

  testWidgets('browses one group at a time and searches by path', (t) async {
    await open(t, base);
    expect(find.text('Third parties'), findsOneWidget);
    expect(find.text('Kivu Traders'), findsNothing);
    await tapOn(t, find.text('Third parties'));
    await tapOn(t, find.text('Customers'));
    expect(find.text('Kivu Traders'), findsOneWidget);
    expect(find.text('Add under Customers'), findsOneWidget);
    await tapOn(t, find.byKey(const Key('coa_top')));
    await t.enterText(find.byKey(const Key('master-search')), 'kivu');
    await settle(t);
    expect(find.text('Third parties › Customers › Kivu Traders'), findsOneWidget);
  });
}
