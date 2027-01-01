import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/layout/screen_header.dart';
import 'package:sakal/core/network/dio_client.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/theme/mobile_document_theme.dart';
import 'package:sakal/core/utils/responsive.dart';
import 'package:sakal/core/widgets/mobile_document_widgets.dart';
import 'package:sakal/features/finance/presentation/screens/bank_statement_entry_screen.dart';
import 'package:sakal/features/finance/presentation/screens/bank_statement_list_screen.dart';

import 'finance_touch_helpers.dart';

const _secureStorage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Object? Function(RequestOptions o) handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    requests.add(o);
    return ResponseBody.fromString(jsonEncode(handler(o) ?? []), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _settle(WidgetTester t, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Stands in for the list: it reclaims the shared header when the entry
/// screen is popped, as every real list screen does.
class _Launcher extends ConsumerStatefulWidget {
  const _Launcher(this.page);
  final Widget page;
  @override
  ConsumerState<_Launcher> createState() => _LauncherState();
}

class _LauncherState extends ConsumerState<_Launcher> with ScreenHeaderMixin<_Launcher> {
  @override
  ScreenHeaderInfo buildScreenHeader() => const ScreenHeaderInfo(title: 'Statements');

  @override
  Widget build(BuildContext context) {
    refreshScreenHeader();
    return Center(
        child: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                    body: TouchLayoutScope(
                        enabled: true, child: MobileDocumentTheme(enabled: true, child: widget.page))))),
            child: const Text('open')));
  }
}

void main() {
  late HttpClientAdapter original;
  late _FakeAdapter fake;
  var unreviewed = false;

  setUp(() {
    unreviewed = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorage, (call) async => call.method == 'readAll' ? <String, String>{} : null);
    original = DioClient.instance.httpClientAdapter;
    fake = _FakeAdapter((o) => switch (o.path) {
          '/rim_bank_accounts' => [
              {
                'id': 'ba-1',
                'bank_name': 'Rawbank',
                'default_format_id': 'f-1',
                'account': {'account_code': 'B01', 'account_name': 'Current account'},
              },
            ],
          '/rim_bank_statement_formats' => [
              {'id': 'f-1', 'format_name': 'Rawbank CSV', 'file_type': 'CSV', 'header_skip_rows': 1, 'column_mapping': {}},
            ],
          '/rih_bank_statement_headers' => [
              {
                'statement_no': 'BS-1',
                'statement_date': '2027-01-01',
                'bank_account_id': 'ba-1',
                'bank_account': {
                  'bank_name': 'Rawbank',
                  'account': {'account_code': 'B01', 'account_name': 'Current account'}
                },
                'period_from': '2026-12-01',
                'period_to': '2026-12-31',
                'opening_balance': 100,
                'closing_balance': 160,
                'status': 'DRAFT',
              },
              {
                'statement_no': 'BS-2',
                'statement_date': '2026-12-01',
                'bank_account': {'bank_name': 'Equity'},
                'period_from': '2026-11-01',
                'period_to': '2026-11-30',
                'status': 'APPROVED',
              },
            ],
          '/rid_bank_statement_lines' => [
              {
                'serial_no': 1,
                'txn_no': 'T1',
                'txn_date': '2026-12-05',
                'remarks': 'Deposit',
                'credit_amount': 60,
                'is_reviewed': !unreviewed,
              },
            ],
          '/rpc/fn_save_bank_statement' => 'BS-9',
          _ => null,
        });
    DioClient.instance.httpClientAdapter = fake;
    DioClient.instance.options
      ..connectTimeout = null
      ..receiveTimeout = null
      ..sendTimeout = null;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_secureStorage, null);
    DioClient.instance.httpClientAdapter = original;
  });

  List<RequestOptions> posts(String path) => fake.requests.where((r) => r.method == 'POST' && r.path == path).toList();

  Future<void> open(WidgetTester t, Widget page, {bool add = true, bool edit = true, bool approve = true}) async {
    await startTouch(t, _Launcher(page), [touchMenu(RouteNames.bankStatements, add: add, edit: edit, approve: approve)]);
    await t.tap(find.text('open'));
    await _settle(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await _settle(t);
    await t.tap(f);
    await _settle(t);
  }

  testWidgets('register lists statements and filters by status', (t) async {
    await startTouch(t, const BankStatementListScreen(), [touchMenu(RouteNames.bankStatements)]);
    await _settle(t);
    expect(find.widgetWithText(DocumentPanel, 'BS-1'), findsOneWidget);
    expect(find.text('2026-12-01 → 2026-12-31'), findsOneWidget);
    await tap(t, find.text('Approved').first);
    expect(find.widgetWithText(DocumentPanel, 'BS-1'), findsNothing);
    expect(find.widgetWithText(DocumentPanel, 'BS-2'), findsOneWidget);
  });

  testWidgets('a hand-entered line needs a date, then the draft saves', (t) async {
    await open(t, const BankStatementEntryScreen());
    await tap(t, find.text('Select bank account'));
    await tap(t, find.textContaining('Rawbank —'));
    expect(find.text('Rawbank CSV (CSV)'), findsOneWidget, reason: 'the default format follows the bank');
    await tap(t, find.text('Select date').first);
    await tap(t, find.text('OK'));
    await tap(t, find.text('Select date').first);
    await tap(t, find.text('OK'));
    await tap(t, find.text('Add line'));
    await t.enterText(labelled('Credit'), '75');
    await tap(t, find.text('Done'));
    expect(find.text('Cr 75.00'), findsOneWidget);
    await tap(t, find.text('Review'));
    await tap(t, find.text('Save draft'));
    expect(find.text('Enter the date on line 1.'), findsOneWidget);
    expect(posts('/rpc/fn_save_bank_statement'), isEmpty);
    await tap(t, find.text('Close'));
    await tap(t, find.text('No date'));
    await tap(t, find.text('Select date'));
    await tap(t, find.text('OK'));
    await tap(t, find.text('Done'));
    await tap(t, find.text('Review'));
    await tap(t, find.text('Save draft'));
    final body = posts('/rpc/fn_save_bank_statement').single.data as Map<String, dynamic>;
    expect((body['p_header'] as Map)['bank_account_id'], 'ba-1');
    expect(((body['p_lines'] as List).single as Map)['credit_amount'], 75);
    expect(find.text('open'), findsOneWidget, reason: 'the entry closed after saving');
  });

  testWidgets('an editor without approve rights cannot approve', (t) async {
    await open(t, const BankStatementEntryScreen(statementNo: 'BS-1', statementDate: '2027-01-01'), approve: false);
    await tap(t, find.text('Review'));
    expect(find.text('Save draft'), findsOneWidget);
    expect(find.text('Save & approve'), findsNothing);
  });

  testWidgets('unreviewed PDF lines block approval until marked', (t) async {
    unreviewed = true;
    await open(t, const BankStatementEntryScreen(statementNo: 'BS-1', statementDate: '2027-01-01'));
    expect(find.textContaining('1 lines extracted from PDF'), findsOneWidget);
    await tap(t, find.text('Review'));
    expect(find.text('Save & approve'), findsNothing);
    await tap(t, find.text('Back to editing'));
    await tap(t, find.text('Mark reviewed'));
    await tap(t, find.text('Review'));
    await tap(t, find.text('Save & approve'));
    expect(posts('/rpc/fn_save_bank_statement'), hasLength(1));
    expect(posts('/rpc/fn_approve_bank_statement'), hasLength(1));
  });

  testWidgets('an approver without edit rights approves the saved draft only', (t) async {
    await open(t, const BankStatementEntryScreen(statementNo: 'BS-1', statementDate: '2027-01-01'),
        add: false, edit: false);
    expect(find.text('Add line'), findsNothing);
    expect(find.text('Upload statement file'), findsNothing);
    await tap(t, find.text('Review'));
    expect(find.text('Save draft'), findsNothing);
    await tap(t, find.text('Approve statement'));
    expect(posts('/rpc/fn_save_bank_statement'), isEmpty);
    expect((posts('/rpc/fn_approve_bank_statement').single.data as Map)['p_statement_no'], 'BS-1');
  });

  testWidgets('lines survive rotation and a tablet width', (t) async {
    await open(t, const BankStatementEntryScreen(statementNo: 'BS-1', statementDate: '2027-01-01'));
    await rotateTouch(t);
    expect(find.text('Cr 60.00'), findsOneWidget);
    expect(t.widget<TextField>(labelled('Opening balance')).controller!.text, '100');
  });
}
