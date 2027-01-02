import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/presentation/screens/payment_terms_screen.dart';

import '../../test_helpers/fake_dio.dart';
import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

void main() {
  late FakeDio dio;
  var failLines = false;
  var failSave = false;

  setUp(() {
    failLines = false;
    failSave = false;
  });

  Future<void> open(WidgetTester t, {Size size = const Size(390, 844), double text = 1}) async {
    dio = installFakeDio((o) {
      switch (o.path) {
        case '/rim_payment_terms' when o.method == 'GET':
          return [
            {'id': 'pt1', 'term_code': 'N30', 'term_name': 'Net 30', 'description': 'Full in 30 days', 'is_active': true},
          ];
        case '/rim_payment_term_lines':
          if (failLines) throw serverError(o, 'lines unavailable', status: 500);
          return [
            {'sequence': 1, 'value_type': 'PERCENT', 'value_amount': 100, 'due_days': 30, 'is_end_of_month': false},
          ];
        case '/rpc/fn_save_payment_term':
          if (failSave) throw serverError(o, 'term code already exists');
          return 'pt1';
      }
      return null;
    });
    phoneView(t, size: size, text: text);
    await pumpApp(t, const PaymentTermsScreen(),
        overrides: [touchMenu(RouteNames.paymentTerms)], session: testSession());
    await settle(t);
  }

  Future<void> done(WidgetTester t) async {
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
  }

  testWidgets('percent lines that do not total 100 are refused', (t) async {
    await open(t);
    await tapOn(t, find.byKey(const Key('master-new')));
    await t.enterText(find.byType(TextFormField).at(0), 'adv');
    await t.enterText(find.byType(TextFormField).at(1), 'Advance');
    await t.enterText(find.byType(TextFormField).at(3), '60');
    await done(t);
    expect(find.text('Percent total 60.00% of 100%.'), findsOneWidget);
    await tapOn(t, find.byKey(const Key('master-save')));
    expect(find.textContaining('must total 100%'), findsOneWidget);
    expect(dio.calls('POST', '/rpc/fn_save_payment_term'), isEmpty);
  });

  testWidgets('edits an existing term and a failed save can be retried', (t) async {
    failSave = true;
    await open(t);
    await tapOn(t, find.text('Net 30'));
    await tapOn(t, find.byKey(const Key('master-save')));
    expect(find.text('term code already exists'), findsOneWidget);
    await tapOn(t, find.text('Close').last);
    failSave = false;
    await tapOn(t, find.byKey(const Key('master-save')));
    final body = dio.calls('POST', '/rpc/fn_save_payment_term').last.data as Map;
    expect((body['p_header'] as Map)['term_id'], 'pt1');
    expect((body['p_lines'] as List).single, containsPair('value_amount', 100.0));
    expect(find.text('Payment term saved.'), findsOneWidget);
  });

  testWidgets('a failed line load explains instead of doing nothing', (t) async {
    failLines = true;
    await open(t);
    await tapOn(t, find.text('Net 30'));
    expect(find.text('lines unavailable'), findsOneWidget);
    expect(find.byKey(const Key('master-save')), findsNothing);
  });

  testWidgets('the sheet fits 320 wide with large text', (t) async {
    await open(t, size: const Size(320, 640), text: 1.4);
    await tapOn(t, find.text('Net 30'));
    expect(t.takeException(), isNull);
  });
}
