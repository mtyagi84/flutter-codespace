import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/utils/responsive.dart';
import 'package:sakal/features/sales/data/models/sales_delivery_header.dart';
import 'package:sakal/features/sales/domain/repositories/sales_delivery_repository.dart';
import 'package:sakal/features/sales/presentation/providers/sales_delivery_providers.dart';
import 'package:sakal/features/sales/presentation/screens/sales_delivery_entry_screen.dart';
import 'package:sakal/features/sales/presentation/screens/sales_delivery_list_screen.dart';

import '../../test_helpers/pump_app.dart';

typedef Data = Map<String, dynamic>;
const invoice = <String, dynamic>{
  'invoice_no': 'INV-031',
  'invoice_date': '2026-07-11',
  'location_id': 'north',
  'location': {'location_name': 'North warehouse'},
  'customer_id': 'buyer',
  'customer': {'account_code': 'C001', 'account_name': 'Mango Stores'},
  'pending_qty': 17,
};

Data item(int line, String name, String type, {num quantity = 2, num delivered = 0, num factor = 1}) => {
      'serial_no': line,
      'product_id': name,
      'uom_id': 'box',
      'uom': {'description': factor == 1 ? 'Piece' : 'Box'},
      'base_qty': quantity,
      'delivered_qty': delivered,
      'uom_conversion_factor': factor,
      'barcode': 'INV-$line',
      'product': {
        'product_name': name,
        'product_code': 'SKU-$line',
        'tracking_type': type,
        'part_number': 'P-$line',
        'base_uom_id': 'base',
        'barcode': 'Base-$line',
        'uoms': [
          {'uom_id': 'box', 'barcode': 'BOX-$line'},
          {'uom_id': 'other', 'barcode': 'WRONG'}
        ],
      },
    };

class DeliveryFixture extends Fake implements SalesDeliveryRepository {
  List<Data> source = [
    item(1, 'Printer paper', 'NONE', quantity: 25, delivered: 12, factor: 12),
    item(2, 'Label printer', 'SERIAL'),
    item(3, 'Thermal labels', 'BATCH_WITH_EXPIRY'),
  ];
  final lots = <Data>[
    {'batch_no': 'LOT-A', 'balance': 1, 'manufacturing_date': '2025-01-01', 'expiry_date': '2026-01-01'},
    {'batch_no': 'LOT-B', 'balance': 6, 'manufacturing_date': '2026-01-01', 'expiry_date': '2030-02-01'},
  ];
  List<Data> savedLines = [], savedBatches = [], savedSerials = [];
  Data? savedHeader;
  bool approved = false, stockFailure = false;
  int lookups = 0, saves = 0;
  String? query;

  Data get header => {
        ...invoice,
        'delivery_no': 'SD-021',
        'delivery_date': '2026-07-12',
        'status': approved ? 'APPROVED' : 'DRAFT'
      };
  @override
  Future<List<Map<String, dynamic>>> getUsersForAutocomplete({
    required String clientId,
    required String companyId,
  }) async =>
      [];
  @override
  Future<List<Map<String, dynamic>>> getCustomerDeliveryLocations({
    required String clientId,
    required String companyId,
    required String customerId,
  }) async =>
      [
        {'id': 'd', 'location_name': 'Central store', 'contact_phone': '123', 'is_default': true}
      ];
  @override
  Future<List<Map<String, dynamic>>> getPendingDeliveryInvoices({
    required String clientId,
    required String companyId,
    String? search,
  }) async {
    query = search;
    return [invoice];
  }

  @override
  Future<List<Map<String, dynamic>>> getInvoiceLines({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
  }) async =>
      source;
  @override
  Future<List<Map<String, dynamic>>> getSerialStockStatus({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
  }) async {
    lookups++;
    expect(locationId, 'north');
    return [
      for (final n in ['A', 'B', 'C', 'D']) {'serial_no': 'SN-$n'}
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> getBatchStockBalance({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
  }) async {
    lookups++;
    expect(locationId, 'north');
    if (stockFailure) throw StateError('Unavailable');
    return lots;
  }

  @override
  Future<String> save({
    required Map<String, dynamic> header,
    required List<Map<String, dynamic>> lines,
    required List<Map<String, dynamic>> batches,
    required List<Map<String, dynamic>> serials,
    Map<String, dynamic>? transport,
    required String userId,
  }) async {
    saves++;
    savedHeader = header;
    savedLines = lines;
    savedBatches = batches;
    savedSerials = serials;
    return 'SD-021';
  }

  @override
  Future<Map<String, dynamic>?> getHeader({
    required String clientId,
    required String companyId,
    required String deliveryNo,
    String? deliveryDate,
  }) async =>
      header;
  @override
  Future<List<Map<String, dynamic>>> getLines({
    required String clientId,
    required String companyId,
    required String deliveryNo,
    required String deliveryDate,
  }) async =>
      savedLines;
  @override
  Future<List<Map<String, dynamic>>> getDeliveryLineSerials({
    required String clientId,
    required String companyId,
    required String deliveryNo,
    required String deliveryDate,
  }) async =>
      savedSerials;
  @override
  Future<List<Map<String, dynamic>>> getDeliveryLineBatches({
    required String clientId,
    required String companyId,
    required String deliveryNo,
    required String deliveryDate,
  }) async =>
      savedBatches;
  @override
  Future<Map<String, dynamic>?> getTransportDetails({
    required String clientId,
    required String companyId,
    required String deliveryNo,
    required String deliveryDate,
  }) async =>
      null;
  @override
  Future<List<Map<String, dynamic>>> getPostedVouchers({
    required String clientId,
    required String companyId,
    required String deliveryNo,
  }) async =>
      [];
  @override
  Future<void> approve({
    required String clientId,
    required String companyId,
    required String deliveryNo,
    required String deliveryDate,
    required String approvedBy,
  }) async {
    approved = true;
  }

  @override
  Future<List<SalesDeliveryHeader>> listDeliveries({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async =>
      [
        if (status != 'APPROVED') SalesDeliveryHeader.fromJson(header),
        if (status != 'DRAFT')
          SalesDeliveryHeader.fromJson({
            ...header,
            'delivery_no': 'SD-020',
            'invoice_no': 'INV-030',
            'customer': {'account_name': 'Harbour Supply'},
            'status': 'APPROVED'
          })
      ];
}

List<Override> deliveryOverrides(DeliveryFixture repo, {bool edit = true, bool approve = true}) => [
      salesDeliveryRepositoryProvider.overrideWithValue(repo),
      syncEngineProvider.overrideWithValue(SyncEngine(null)),
      menuProvider.overrideWith((_) => [
            MenuModule.fromJson({
              'module_code': 'SALE',
              'module_name': 'Sales',
              'groups': [
                {
                  'group_code': 'TX',
                  'group_name': 'Transactions',
                  'features': [
                    {
                      'feature_code': 'SD',
                      'feature_name': 'Deliveries',
                      'screen_name': RouteNames.salesDeliveries,
                      'edit_allowed': edit,
                      'approve_allowed': approve,
                      'add_allowed': edit
                    },
                  ]
                }
              ],
            })
          ]),
    ];

Future<void> tapIt(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  late DeliveryFixture repo;
  setUp(() => repo = DeliveryFixture());
  Future<void> start(WidgetTester t,
      {bool saved = false,
      bool edit = true,
      bool approve = true,
      bool barcode = true,
      bool parts = true,
      bool packOnly = false,
      bool offline = false,
      bool list = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 720);
    addTearDown(t.view.reset);
    await pumpApp(
        t,
        TouchLayoutScope(
            enabled: true,
            child: list
                ? const SalesDeliveryListScreen()
                : SalesDeliveryEntryScreen(
                    editDeliveryNo: saved ? 'SD-021' : null, editDeliveryDate: saved ? '2026-07-12' : null)),
        session: testSession(offlineMode: offline).copyWith(
            enableBarcode: barcode,
            enablePartNumber: parts,
            qtyEntryMode: packOnly ? 'PACK_ONLY' : 'PACK_AND_LOOSE'),
        overrides: deliveryOverrides(repo, edit: edit, approve: approve));
    await t.pumpAndSettle();
    if (saved || list) return;
    await tapIt(t, find.text('Select invoice'));
    await t.enterText(find.byType(TextField).last, 'INV-031');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(repo.query, 'INV-031');
    await tapIt(t, find.textContaining('INV-031 ·'));
  }

  testWidgets('only pending invoice items, correct packs and matching barcode, dates and manual serials',
      (t) async {
    repo.source.add(item(4, 'Plain rolls', 'BATCH', quantity: 1));
    await start(t);
    expect(find.text('Select invoice'), findsNothing);
    expect(find.byTooltip('Scan item barcode'), findsOneWidget);
    expect(find.textContaining('BOX-1'), findsOneWidget);
    expect(find.textContaining('WRONG'), findsNothing);
    expect(find.textContaining('Base-1'), findsNothing);
    expect(find.textContaining('P-1'), findsOneWidget);
    expect(find.text('Batches'), findsOneWidget);
    expect(find.textContaining('Expired 01 Jan 2026'), findsNWidgets(2));
    await tapIt(t, find.text('Find item'));
    await t.enterText(find.byType(TextField).last, 'P-2');
    await t.pumpAndSettle();
    await tapIt(t, find.text('[SKU-2] Label printer'));
    await tapIt(t, find.text('Serial numbers'));
    expect(find.byTooltip('Scan serial number'), findsOneWidget);
    await tapIt(t, find.text('SN-A'));
    await tapIt(t, find.text('SN-C'));
    await tapIt(t, find.text('Done'));
    await tapIt(t, find.text('Batches & expiry'));
    expect(find.byTooltip('Scan batch'), findsOneWidget);
    expect(find.textContaining('Made 01 Jan 2025'), findsOneWidget);
    await tapIt(t, find.text('Done'));
    await tapIt(t, find.text('Save Draft'));
    expect(repo.savedHeader?['ship_to_location_name'], 'Central store');
    expect(repo.savedLines.first, containsPair('qty_pack', 1));
    expect(repo.savedLines.first, containsPair('qty_loose', 1));
    expect(repo.savedLines.first, containsPair('base_qty', 13));
    expect(repo.savedLines.first, containsPair('barcode', 'INV-1'));
    expect(repo.savedSerials, [
      {'line_serial': 2, 'serial_no': 'SN-B'},
      {'line_serial': 2, 'serial_no': 'SN-C'}
    ]);
    expect(repo.savedBatches.map((b) => b['line_serial']), [3, 3, 4]);
    expect(repo.savedBatches.first['manufacturing_date'], '2025-01-01');
    expect(repo.savedBatches.first['expiry_date'], '2026-01-01');
    expect(repo.savedBatches[1]['base_qty'], 1);
  });

  testWidgets('barcode and part numbers off, manual lookup, pack only, partial delivery and rotation',
      (t) async {
    repo.source = [item(1, 'Paper', 'NONE', quantity: 24, factor: 12), item(2, 'Pens', 'NONE')];
    await start(t, barcode: false, parts: false, packOnly: true);
    expect(find.textContaining('P-1'), findsNothing);
    expect(find.byTooltip('Scan item barcode'), findsNothing);
    expect(find.text('Find item'), findsOneWidget);
    expect(find.text('Loose'), findsNothing);
    await tapIt(t, find.byTooltip('Remove line').last);
    await tapIt(t, find.text('Remove from delivery'));
    t.view.physicalSize = const Size(812, 375);
    await t.pumpAndSettle();
    await t.enterText(find.text('2.00'), '1');
    t.view.viewInsets = const FakeViewPadding(bottom: 180);
    await t.pumpAndSettle();
    expect(find.text('Save Draft'), findsNothing);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await tapIt(t, find.text('Save Draft'));
    expect(repo.savedLines.single['base_qty'], 12);
    expect(repo.savedLines.single['invoice_line_serial'], 1);
  });

  void existing({bool approved = false}) {
    repo.approved = approved;
    repo.source = [
      item(1, 'Printer', 'SERIAL', quantity: 4, delivered: 3),
      item(2, 'Ink', 'BATCH_WITH_EXPIRY', quantity: 1)
    ];
    repo.savedLines = [
      for (final r in repo.source)
        {...r, 'invoice_line_serial': r['serial_no'], 'qty_pack': 1, 'qty_loose': 0, 'base_qty': 1}
    ];
    repo.savedSerials = [
      {'line_serial': 1, 'serial_no': 'SN-D'}
    ];
    repo.savedBatches = [
      {...repo.lots.last, 'line_serial': 2, 'base_qty': 1}
    ];
  }

  testWidgets('approved delivery uses saved selections even when sold out', (t) async {
    existing(approved: true);
    repo.lots.clear();
    await start(t, saved: true);
    expect(repo.lookups, 0);
    expect(find.text('Save Draft'), findsNothing);
    expect(find.byTooltip('Remove line'), findsNothing);
    expect(find.textContaining('LOT-B'), findsOneWidget);
    await tapIt(t, find.text('Serial numbers'));
    expect(find.text('SN-D'), findsOneWidget);
    expect(find.text('Auto select'), findsNothing);
    expect(t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).onChanged, isNull);
  });

  testWidgets('only the unchanged saved draft can be approved, old draft does not inflate pending',
      (t) async {
    existing();
    await start(t, saved: true);
    await tapIt(t, find.text('Approve'));
    expect(find.text('Review delivery'), findsOneWidget);
    expect(find.text('SN-D'), findsOneWidget);
    await tapIt(t, find.text('Back to delivery'));
    await t.enterText(find.text('1.00').first, '2');
    await tapIt(t, find.text('Approve'));
    expect(find.textContaining('Save your changes'), findsOneWidget);
    expect(repo.approved, isFalse);
    await tapIt(t, find.text('Close'));
    await tapIt(t, find.text('Save Draft'));
    expect(find.textContaining('cannot exceed'), findsWidgets);
    expect(repo.saves, 0);
  });

  testWidgets('approval without editing and a clean read-only reload', (t) async {
    existing();
    await start(t, saved: true, edit: false);
    expect(find.text('Save Draft'), findsNothing);
    await tapIt(t, find.text('Approve'));
    t.view.physicalSize = const Size(840, 390);
    await t.pumpAndSettle();
    await tapIt(t, find.text('Confirm approval'));
    expect(repo.approved, isTrue);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Approved delivery'), findsOneWidget);
  });

  testWidgets('draft must replace unavailable saved serial and a depleted lot', (t) async {
    existing();
    repo.savedSerials.single['serial_no'] = 'SN-GONE';
    repo.lots.removeLast();
    await start(t, saved: true, approve: false);
    expect(find.text('Approve'), findsNothing);
    await tapIt(t, find.text('Save Draft'));
    expect(find.textContaining('Remove unavailable'), findsOneWidget);
    expect(repo.saves, 0);
    await tapIt(t, find.text('Close'));
    await tapIt(t, find.text('Serial numbers'));
    await tapIt(t, find.text('Auto select'));
    await tapIt(t, find.text('Done'));
    await tapIt(t, find.text('Save Draft'));
    expect(find.textContaining('exceeds available'), findsOneWidget);
    expect(repo.saves, 0);
  });

  testWidgets('same product on multiple lines shares stock, never double assigns', (t) async {
    repo.source = [
      item(1, 'Printer', 'SERIAL'),
      item(2, 'Printer', 'SERIAL'),
      item(3, 'Labels', 'BATCH'),
      item(4, 'Labels', 'BATCH')
    ];
    await start(t);
    expect(repo.lookups, 2);
    await tapIt(t, find.text('Save Draft'));
    expect(repo.savedSerials.map((s) => s['serial_no']).toSet(), {'SN-A', 'SN-B', 'SN-C', 'SN-D'});
    expect(repo.savedBatches.where((b) => b['batch_no'] == 'LOT-A').length, 1);
    expect(repo.savedBatches.last['base_qty'], 2);
  });

  testWidgets('retry failed stock and reject an overallocated batch', (t) async {
    repo.source = [item(1, 'Labels', 'BATCH', quantity: 2)];
    repo.stockFailure = true;
    await start(t);
    repo.stockFailure = false;
    await tapIt(t, find.text('Retry stock'));
    await tapIt(t, find.text('Batches'));
    await t.enterText(find.text('1.00').first, '2');
    await t.enterText(find.text('1.00').last, '0');
    await tapIt(t, find.text('Done'));
    await tapIt(t, find.text('Save Draft'));
    expect(find.textContaining('exceeds available'), findsOneWidget);
    expect(repo.saves, 0);
  });

  testWidgets('list filters by invoice and status, no creation for viewer', (t) async {
    await start(t, list: true, edit: false);
    expect(find.text('New delivery'), findsNothing);
    expect(find.text('Harbour Supply'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'inv-031');
    await t.pumpAndSettle();
    expect(find.text('Mango Stores'), findsOneWidget);
    expect(find.text('Harbour Supply'), findsNothing);
    await t.enterText(find.byType(TextField).first, '');
    await tapIt(t, find.text('Approved').first);
    expect(find.text('Mango Stores'), findsNothing);
    expect(find.text('Harbour Supply'), findsOneWidget);
  });

  testWidgets('no scan controls when disabled, full manual batch and serial search remains', (t) async {
    repo.lots.first['expiry_date'] = null;
    await start(t, barcode: false, offline: true);
    expect(find.textContaining('Expiry missing'), findsOneWidget);
    await tapIt(t, find.text('Serial numbers'));
    expect(find.byTooltip('Scan serial number'), findsNothing);
    await t.enterText(find.byType(TextField).first, 'sn-d');
    await t.pumpAndSettle();
    expect(find.text('SN-D'), findsOneWidget);
    expect(find.text('SN-A'), findsNothing);
    await tapIt(t, find.text('Done'));
    await tapIt(t, find.text('Batches & expiry'));
    expect(find.byTooltip('Scan batch'), findsNothing);
    await t.enterText(find.byType(TextField).first, 'lot-a');
    await t.pumpAndSettle();
    expect(find.text('LOT-A'), findsOneWidget);
    expect(find.text('LOT-B'), findsNothing);
  });

  testWidgets('an offline session cannot approve a saved delivery', (t) async {
    existing();
    await start(t, saved: true, offline: true);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Save Draft'), findsOneWidget);
  });

  testWidgets('incomplete serial selections cannot be saved, removed lines can be restored', (t) async {
    existing();
    await start(t, saved: true);
    await tapIt(t, find.byTooltip('Remove line').first);
    await tapIt(t, find.text('Remove from delivery'));
    await tapIt(t, find.text('Restore item'));
    await tapIt(t, find.text('[SKU-1] Printer'));
    await tapIt(t, find.text('Serial numbers'));
    await tapIt(t, find.text('Clear all'));
    await tapIt(t, find.text('Done'));
    await tapIt(t, find.text('Save Draft'));
    expect(find.textContaining('Serial numbers selected'), findsOneWidget);
    expect(repo.saves, 0);
  });

  testWidgets('fractional batch displays exactly and rejects one extra ten-thousandth', (t) async {
    repo.source = [item(1, 'Oil', 'BATCH', quantity: 0.1234)];
    await start(t);
    expect(find.textContaining('LOT-A × 0.1234'), findsOneWidget);
    await t.enterText(find.text('0.1234'), '0.1235');
    await tapIt(t, find.text('Save Draft'));
    expect(find.textContaining('cannot exceed'), findsWidgets);
    expect(repo.saves, 0);
  });

  testWidgets('pack-only conversion keeps the whole pending base quantity before rounding', (t) async {
    repo.source = [item(1, 'Paper', 'NONE', quantity: 13, factor: 12)];
    await start(t, packOnly: true);
    expect(find.text('Loose'), findsNothing);
    expect(find.text('1.0833'), findsOneWidget);
    expect(find.textContaining('Rounded packs'), findsOneWidget);
    await tapIt(t, find.text('Save Draft'));
    expect(repo.savedLines.single['base_qty'], 13);
  });

  testWidgets('a manual batch split persists, partial dispatch keeps the source line number', (t) async {
    repo.source = [item(5, 'Tape', 'BATCH', quantity: 2)];
    await start(t);
    await tapIt(t, find.text('Batches'));
    await tapIt(t, find.text('Clear all'));
    await t.enterText(find.text('0').last, '2');
    await tapIt(t, find.text('Done'));
    await tapIt(t, find.text('Save Draft'));
    expect(repo.savedBatches.single['batch_no'], 'LOT-B');
    expect(repo.savedBatches.single['line_serial'], 1);
    expect(repo.savedBatches.single['base_qty'], 2);
    expect(repo.savedLines.single['invoice_line_serial'], 5);
  });

  testWidgets('a missing product cannot silently bypass tracking controls', (t) async {
    repo.source = [item(1, 'Ink', 'SERIAL')..remove('product')];
    await start(t);
    await tapIt(t, find.text('Save Draft'));
    expect(find.textContaining('Tracking information is missing'), findsWidgets);
    expect(repo.saves, 0);
  });
}
