import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/features/finance/presentation/widgets/finance_account_picker.dart';

import '../../test_helpers/pump_app.dart';

// SakalAutocomplete opens a bottom sheet instead of an inline overlay below
// 600px. These checks moved here from the Journal Voucher tests once that
// screen gained its own phone layout and stopped hosting this picker on
// phones; other screens still use it there.
const _accounts = [
  {
    'id': 'acc-101',
    'account_code': 'EXP-101',
    'account_name': 'Office Rent',
    'account_nature': 'General',
    'posting_allowed': true,
    'parent': {'account_name': 'Expenses'},
  },
  {
    'id': 'acc-201',
    'account_code': 'INC-201',
    'account_name': 'Rent Received',
    'account_nature': 'General',
    'posting_allowed': true,
    'parent': {'account_name': 'Income'},
  },
];

class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final focus = FocusNode();
  String? picked;
  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        FinanceAccountPicker(
            accounts: _accounts, focusNode: focus, onSelected: (a) => setState(() => picked = a['id'] as String)),
        TextButton(onPressed: focus.requestFocus, child: const Text('Focus picker')),
        Text('picked: ${picked ?? '-'}'),
      ]));
}

void main() {
  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpApp(tester, const _Host(), session: testSession());
    await tester.pumpAndSettle();
  }

  Finder field() => find.byType(TextFormField).first;

  testWidgets('tap opens the sheet, close and reopen, search filters, select closes with the value',
      (tester) async {
    await pump(tester);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(field(), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(field(), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), 'Office');
    await tester.pumpAndSettle();
    expect(find.text('Office Rent'), findsOneWidget);
    expect(find.text('Rent Received'), findsNothing);
    await tester.tap(find.text('Office Rent'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('[EXP-101] Office Rent'), findsOneWidget);
    expect(find.text('picked: acc-101'), findsOneWidget);
  });

  testWidgets('code, name and parent columns fit the sheet at 375px', (tester) async {
    await pump(tester);
    await tester.tap(field(), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final text in ['Office Rent', 'Expenses', 'Rent Received', 'Income']) {
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('requesting focus opens the sheet, and selecting does not reopen it', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Focus picker'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.text('Office Rent'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(BottomSheet), findsNothing);
  });
}
