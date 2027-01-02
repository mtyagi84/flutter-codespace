import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/presentation/screens/additional_charges_screen.dart';

import '../../test_helpers/fake_dio.dart';
import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

void main() {
  late FakeDio dio;
  var failSave = false;

  Future<void> open(WidgetTester t, {bool edit = true, Size size = const Size(390, 844), double text = 1}) async {
    dio = installFakeDio((o) {
      if (o.path == '/rim_additional_charges' && o.method == 'GET') {
        return [
          {'id': 'ch1', 'charge_code': 'FRT', 'charge_name': 'Freight', 'applicable_on': 'BOTH', 'nature': 'ADD',
           'amount_or_percent': 'AMOUNT', 'default_amount': 25, 'is_taxable': false, 'is_active': true},
          {'id': 'ch2', 'charge_code': 'RBT', 'charge_name': 'Rebate', 'applicable_on': 'PURCHASE', 'nature': 'DEDUCT',
           'amount_or_percent': 'PERCENT', 'default_percent': 2, 'is_taxable': false, 'is_active': false},
        ];
      }
      if (o.path == '/rim_additional_charges' && failSave) throw serverError(o, 'duplicate charge code');
      return null;
    });
    phoneView(t, size: size, text: text);
    await pumpApp(t, const AdditionalChargesScreen(),
        overrides: [
          touchMenu(RouteNames.additionalCharges, add: edit, edit: edit),
          accountsProvider.overrideWith((ref) async => []),
        ],
        session: testSession());
    await settle(t);
  }

  setUp(() => failSave = false);

  testWidgets('lists charges with their direction and filters inactive ones', (t) async {
    await open(t);
    expect(find.text('Freight'), findsOneWidget);
    expect(find.text('Deducts'), findsOneWidget);
    await tapOn(t, find.text('Inactive').first);
    expect(find.text('Freight'), findsNothing);
    expect(find.text('Rebate'), findsOneWidget);
  });

  testWidgets('adds a charge type from the sheet', (t) async {
    await open(t);
    await tapOn(t, find.byKey(const Key('master-new')));
    await t.enterText(find.byType(TextFormField).at(0), 'ins');
    await t.enterText(find.byType(TextFormField).at(1), 'Insurance');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    await tapOn(t, find.byKey(const Key('master-save')));
    final body = dio.calls('POST', '/rim_additional_charges').single.data as Map;
    expect(body['charge_code'], 'INS');
    expect(body['charge_name'], 'Insurance');
    expect(find.text('Charge type saved.'), findsOneWidget);
  });

  testWidgets('a failed save keeps the sheet open and usable', (t) async {
    failSave = true;
    await open(t);
    await tapOn(t, find.text('Freight'));
    await tapOn(t, find.byKey(const Key('master-save')));
    expect(find.text('duplicate charge code'), findsOneWidget);
    await tapOn(t, find.text('Close').last);
    failSave = false;
    await tapOn(t, find.byKey(const Key('master-save')));
    expect(dio.calls('PATCH', '/rim_additional_charges'), hasLength(2));
  });

  testWidgets('read-only users see the form without Save', (t) async {
    await open(t, edit: false);
    expect(find.byKey(const Key('master-new')), findsNothing);
    await tapOn(t, find.text('Freight'));
    expect(find.byKey(const Key('master-save')), findsNothing);
  });

  testWidgets('the sheet fits 320 wide with large text', (t) async {
    await open(t, size: const Size(320, 640), text: 1.4);
    await tapOn(t, find.text('Freight'));
    expect(t.takeException(), isNull);
  });
}
