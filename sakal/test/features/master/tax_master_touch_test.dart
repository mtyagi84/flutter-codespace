import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/presentation/screens/tax_master_screen.dart';

import '../../test_helpers/fake_dio.dart';
import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

Map<String, dynamic> _tax(String id, String code, String name, {String calc = 'PERCENTAGE'}) => {
      'id': id, 'client_id': 'client-001', 'company_id': 'company-001', 'tax_code': code, 'tax_name': name,
      'tax_type_code': 'VAT', 'calculation_type': calc, 'is_active': true,
    };

void main() {
  late FakeDio dio;
  var failSources = false;

  setUp(() => failSources = false);

  Future<void> open(WidgetTester t) async {
    dio = installFakeDio((o) {
      switch (o.path) {
        case '/rim_tax_types':
          return [{'id': 'tt1', 'tax_type_code': 'VAT', 'type_name': 'Value added tax'}];
        case '/rim_taxes' when o.method == 'GET':
          return [_tax('t1', 'TVA', 'TVA 16%'), _tax('t2', 'CSS', 'Surcharge on TVA', calc: 'COMPOUND')];
        case '/rim_tax_rates':
          return [
            {'id': 'r1', 'client_id': 'client-001', 'company_id': 'company-001', 'tax_id': 't1', 'rate_label': 'STANDARD',
             'rate': 16, 'effective_from': '2020-01-01', 'is_active': true},
          ];
        case '/rim_tax_compound_sources':
          if (failSources) throw serverError(o, 'sources unavailable', status: 500);
          return [{'source_tax_id': 't1'}];
      }
      return null;
    });
    phoneView(t);
    await pumpApp(t, const TaxMasterScreen(), overrides: [touchMenu(RouteNames.taxMaster)], session: testSession());
    await settle(t);
  }

  testWidgets('lists taxes with their rate and kind', (t) async {
    await open(t);
    expect(find.text('TVA 16%'), findsOneWidget);
    expect(find.textContaining('16%  ·'), findsOneWidget);
    expect(find.text('Compound'), findsOneWidget);
    await t.enterText(find.byKey(const Key('master-search')), 'css');
    await settle(t);
    expect(find.text('TVA 16%'), findsNothing);
  });

  testWidgets('a compound tax whose sources failed to load cannot be saved', (t) async {
    failSources = true;
    await open(t);
    await tapOn(t, find.text('Surcharge on TVA'));
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    await tapOn(t, find.text('Close').last);
    await tapOn(t, find.text('Update Tax'));
    expect(dio.calls('PATCH', '/rim_taxes'), isEmpty);
    expect(dio.calls('POST', '/rpc/fn_replace_compound_sources'), isEmpty);
  });
}
