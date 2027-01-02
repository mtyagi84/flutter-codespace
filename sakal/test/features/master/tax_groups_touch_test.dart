import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/presentation/screens/tax_groups_screen.dart';

import '../../test_helpers/fake_dio.dart';
import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

Map<String, dynamic> _group(String id, String code, String name) => {
      'id': id, 'client_id': 'client-001', 'company_id': 'company-001',
      'group_code': code, 'group_name': name, 'applicable_on': 'BOTH', 'is_active': true,
    };
Map<String, dynamic> _tax(String id, String code, String name) => {
      'id': id, 'client_id': 'client-001', 'company_id': 'company-001',
      'tax_code': code, 'tax_name': name, 'tax_type_code': 'VAT', 'is_active': true,
    };

void main() {
  late FakeDio dio;
  var groups = <Map<String, dynamic>>[];
  var members = <Map<String, dynamic>>[];
  var failMembers = false;

  setUp(() {
    groups = [_group('g1', 'STD', 'Standard 16%'), _group('g2', 'EXP', 'Exempt')];
    members = [
      {'id': 'm1', 'client_id': 'client-001', 'company_id': 'company-001', 'tax_group_id': 'g1', 'tax_id': 't1', 'sequence_no': 1},
    ];
    failMembers = false;
  });

  Future<void> open(WidgetTester t, {bool edit = true}) async {
    dio = installFakeDio((o) {
      switch (o.path) {
        case '/rim_tax_groups' when o.method == 'GET':
          return groups;
        case '/rim_taxes':
          return [_tax('t1', 'TVA', 'TVA 16%'), _tax('t2', 'IPR', 'IPR 3%')];
        case '/rim_tax_group_members':
          if (failMembers) throw serverError(o, 'members unavailable', status: 500);
          return members.where((m) => o.queryParameters['tax_group_id'] == 'eq.${m['tax_group_id']}').toList();
      }
      return null;
    });
    phoneView(t);
    await pumpApp(t, const TaxGroupsScreen(),
        overrides: [touchMenu(RouteNames.taxGroups, add: edit, edit: edit)], session: testSession());
    await settle(t);
  }

  List<dynamic> replaced() =>
      (dio.calls('POST', '/rpc/fn_replace_group_members').single.data as Map)['p_members'] as List;

  testWidgets('removing every tax from a group really removes them', (t) async {
    await open(t);
    await tapOn(t, find.text('Standard 16%'));
    expect(find.text('[TVA] TVA 16%'), findsOneWidget);
    await tapOn(t, find.byKey(const ValueKey('tax_member_remove_t1')));
    await tapOn(t, find.byKey(const Key('master-save')));
    expect(replaced(), isEmpty);
  });

  testWidgets('a failed member load blocks saving instead of wiping the taxes', (t) async {
    failMembers = true;
    await open(t);
    await tapOn(t, find.text('Standard 16%'));
    expect(find.text('members unavailable'), findsOneWidget);
    await tapOn(t, find.byKey(const Key('master-save')));
    expect(dio.calls('POST', '/rpc/fn_replace_group_members'), isEmpty);
    expect(dio.calls('PATCH', '/rim_tax_groups'), isEmpty);
  });

  testWidgets('a new group takes its taxes without touching another group', (t) async {
    await open(t);
    await tapOn(t, find.byKey(const Key('master-new')));
    await t.enterText(find.byKey(const Key('tax_group_code')), 'red');
    await t.enterText(find.byKey(const Key('tax_group_name')), 'Reduced');
    await tapOn(t, find.byKey(const Key('tax_member_add')));
    await tapOn(t, find.text('[IPR] IPR 3%'));
    // The new row is not in the reloaded list: it must not fall back to g1.
    await tapOn(t, find.byKey(const Key('master-save')));
    expect(dio.calls('POST', '/rpc/fn_replace_group_members'), isEmpty);
    expect(find.textContaining('could not be found again'), findsOneWidget);
    groups.add(_group('g3', 'RED', 'Reduced'));
    await tapOn(t, find.text('Close').last);
    await tapOn(t, find.byKey(const Key('master-save')));
    expect((dio.calls('POST', '/rpc/fn_replace_group_members').single.data as Map)['p_group_id'], 'g3');
    expect(dio.calls('POST', '/rim_tax_groups'), hasLength(1), reason: 'the retry updates the saved group');
  });

  testWidgets('taxes reorder with the arrow buttons', (t) async {
    members.add({'id': 'm2', 'client_id': 'client-001', 'company_id': 'company-001', 'tax_group_id': 'g1', 'tax_id': 't2', 'sequence_no': 2});
    await open(t);
    await tapOn(t, find.text('Standard 16%'));
    await tapOn(t, find.byTooltip('Move up').last);
    await tapOn(t, find.byKey(const Key('master-save')));
    expect([for (final m in replaced()) (m as Map)['tax_id']], ['t2', 't1']);
  });
}
