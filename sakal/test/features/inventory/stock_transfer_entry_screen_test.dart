import 'dart:convert';
import 'package:drift/native.dart';
import 'package:sakal/core/database/app_database.dart';
import 'package:sakal/features/inventory/data/datasources/stock_transfer_local_ds.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/layout/screen_header.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/utils/responsive.dart';
import 'package:sakal/core/utils/product_lookup.dart';
import 'package:sakal/core/widgets/sakal_autocomplete.dart';
import 'package:sakal/core/widgets/sakal_field_card.dart';
import 'package:sakal/features/inventory/domain/repositories/stock_transfer_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/stock_transfer_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_transfer_entry_screen.dart';

import '../../test_helpers/pump_app.dart';

class MockStockTransferRepository extends Mock implements StockTransferRepository {}

class _FakeStringDynamicMap extends Fake implements Map<String, dynamic> {}
class _FakeStringDynamicMapList extends Fake implements List<Map<String, dynamic>> {}

Future<void> _pumpBriefly(WidgetTester tester, {int times = 5}) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void _useMobileViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Finder _findFieldLabel(String label) => find.byWidgetPredicate(
      (w) => w is RichText && w.maxLines == 1 && w.text.toPlainText().toUpperCase().contains(label.toUpperCase()),
    );

/// The screen's title/subtitle/badge no longer render as body text — they're
/// posted to the shared TopBar via ScreenHeaderMixin (screen_header.dart),
/// and pumpApp() doesn't include a TopBar in its pumped tree at all. Read
/// the posted ScreenHeaderInfo back from the provider instead of searching
/// for rendered text.
ScreenHeaderInfo? _readHeader(WidgetTester tester, Finder screenFinder) =>
    ProviderScope.containerOf(tester.element(screenFinder)).read(screenHeaderProvider);

void main() {
  late MockStockTransferRepository mockRepo;

  setUpAll(() {
    registerFallbackValue(const ProductLookup(barcodes: false, partNumbers: false));
    registerFallbackValue(_FakeStringDynamicMap());
    registerFallbackValue(_FakeStringDynamicMapList());
  });

  setUp(() {
    mockRepo = MockStockTransferRepository();
    // _init() calls getUsersForAutocomplete() unconditionally to resolve
    // signature names — an unstubbed Mock call throws, silently caught by
    // _init()'s own try/catch, which broke every resume-flow assertion
    // depending on post-load state (e.g. the header title).
    when(() => mockRepo.getUsersForAutocomplete(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => []);
    when(() => mockRepo.getLocations(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => [
          {'id': 'loc-001', 'location_name': 'Main Warehouse'},
          {'id': 'loc-002', 'location_name': 'Branch Store'},
        ]);
    when(() => mockRepo.getInterLocationModel(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => 'SIMPLE');
    when(() => mockRepo.getAdditionalCharges(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
        )).thenAnswer((_) async => []);
    when(() => mockRepo.getCostPrices(
          clientId: any(named: 'clientId'),
          companyId: any(named: 'companyId'),
          locationId: any(named: 'locationId'),
          productIds: any(named: 'productIds'),
        )).thenAnswer((_) async => <String, num>{});
  });

  List<Override> overrides({SyncEngine? engine}) => [
        accessibleLocationsProvider.overrideWith((ref) async => [
          {'id': 'loc-001', 'location_name': 'Main Warehouse'},
          {'id': 'loc-002', 'location_name': 'Branch Store'},
        ]),
        stockTransferRepositoryProvider.overrideWithValue(mockRepo),
        syncEngineProvider.overrideWithValue(engine ?? SyncEngine(null)),
      ];

  group('New (blank) transfer', () {
    testWidgets('renders the blank form with all key fields, empty lines, and the charges section', (tester) async {
      await pumpApp(tester, const StockTransferEntryScreen(), overrides: overrides(), session: testSession());
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);

      final header = _readHeader(tester, find.byType(StockTransferEntryScreen));
      expect(header?.title, 'New Stock Transfer');
      expect(header?.subtitle, 'Unsaved draft');
      expect(_findFieldLabel('MODE'), findsOneWidget);
      expect(_findFieldLabel('FROM LOCATION'), findsOneWidget);
      expect(_findFieldLabel('TO LOCATION'), findsOneWidget);
      expect(_findFieldLabel('TRANSFER NO'), findsOneWidget);
      expect(_findFieldLabel('TRANSFER DATE'), findsOneWidget);
      expect(_findFieldLabel('REMARKS'), findsOneWidget);

      expect(find.text('Transfer Lines'), findsOneWidget);
      expect(find.text('No lines yet — add a product.'), findsOneWidget);
      expect(find.text('Add Line'), findsOneWidget);

      // Charges section is always present, even when empty.
      expect(find.text('Additional Charges'), findsOneWidget);
      expect(find.text('No additional charges (freight, loading, handling…).'), findsOneWidget);
      expect(find.text('Add Charge'), findsNothing); // no configured charge types in this fixture

      expect(find.text('Save Draft'), findsOneWidget);
      // Default (desktop) viewport now routes Save Draft into the TopBar's
      // own header actions (button-consolidation rollout) — a brand-new,
      // never-saved transfer has no Approve/Print yet (both require a real
      // transferNo), so exactly one action (Save Draft) is expected here.
      expect(header?.actions.length, 1);
      expect(find.text('Approve'), findsNothing);
    });

    testWidgets('blocks save and shows a validation message when locations are incomplete', (tester) async {
      await pumpApp(tester, const StockTransferEntryScreen(), overrides: overrides(), session: testSession());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Draft'));
      await _pumpBriefly(tester);

      expect(find.text('Select both From Location and To Location.'), findsOneWidget);
      verifyNever(() => mockRepo.save(
            header: any(named: 'header'),
            lines: any(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            charges: any(named: 'charges'),
            userId: any(named: 'userId'),
          ));
    });
  });

  group('Editing an existing DRAFT (resume flow, DIRECT mode)', () {
    void stubExistingDraft({bool request = false}) {
      when(() => mockRepo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            transferNo: any(named: 'transferNo'),
            transferDate: any(named: 'transferDate'),
          )).thenAnswer((_) async => {
            'transfer_no': 'ST-001',
            'transfer_date': '2026-07-01',
            'status': 'DRAFT',
            'from_location_id': 'loc-001',
            'to_location_id': 'loc-002',
            'against_request': request,
            'source_request_no': request ? 'REQ-1' : null,
            'source_request_date': request ? '2026-07-01' : null,
            'remarks': 'Original remarks',
          });
      when(() => mockRepo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            transferNo: any(named: 'transferNo'),
            transferDate: any(named: 'transferDate'),
          )).thenAnswer((_) async => [
            {
              if (request) 'source_request_line_serial': 5,
              'product_id': 'prod-001',
              'product': {'product_code': 'WID-A', 'product_name': 'Widget A', 'tracking_type': 'NONE'},
              'uom_id': 'uom-001',
              'uom': {'description': 'Piece'},
              'uom_conversion_factor': 1,
              'qty_pack': 10,
              'qty_loose': 0,
              'remarks': 'Line remark',
              'charge_amount': 0,
            },
          ]);
      when(() => mockRepo.getCharges(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            transferNo: any(named: 'transferNo'),
            transferDate: any(named: 'transferDate'),
          )).thenAnswer((_) async => []);
    }

    testWidgets('resuming a request draft checks the current remaining amount by source line', (t) async {
      _useMobileViewport(t);
      stubExistingDraft(request: true);
      when(() => mockRepo.getRequestLines(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId'),
            requestNo: 'REQ-1', requestDate: '2026-07-01',
          )).thenAnswer((_) async => [
            {'serial_no': 1, 'product_id': 'prod-001', 'base_qty': 12, 'transferred_qty': 0},
            {'serial_no': 5, 'product_id': 'prod-001', 'base_qty': 12, 'transferred_qty': 4},
          ]);
      await pumpApp(t, const StockTransferEntryScreen(editTransferNo: 'ST-001', editTransferDate: '2026-07-01'),
          overrides: overrides(), session: testSession());
      await t.pumpAndSettle();
      expect(find.text('Remaining · 8 base units'), findsOneWidget);
      expect(find.text('Find or add product'), findsNothing);
      await t.tap(find.byKey(const Key('save_transfer')));
      await t.pumpAndSettle();
      expect(find.textContaining('cannot exceed'), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
    });

    testWidgets('phone approval confirms the saved transfer and blocks unsaved edits', (t) async {
      _useMobileViewport(t);
      t.view.physicalSize = const Size(320, 640);
      stubExistingDraft();
      final permission = MenuFeature.fromJson({
        'feature_code': 'ST', 'feature_name': 'Transfers', 'screen_name': RouteNames.stockTransfers,
        'edit_allowed': true, 'approve_allowed': true,
      });
      await pumpApp(t, const StockTransferEntryScreen(editTransferNo: 'ST-001', editTransferDate: '2026-07-01'),
          overrides: [...overrides(), menuProvider.overrideWith((_) => [
            MenuModule(moduleCode: 'IN', moduleName: 'Inventory', serialNo: 1, groups: [
              MenuGroup(groupCode: 'T', groupName: 'Transactions', serialNo: 1, features: [permission]),
            ]),
          ])], session: testSession());
      await t.pumpAndSettle();
      await t.tap(find.text('Approve'));
      await t.pumpAndSettle();
      expect(find.text('Approve transfer'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('transfer_pack_prod-001')), '9');
      await t.pumpAndSettle();
      await t.tap(find.text('Approve'));
      await t.pumpAndSettle();
      expect(find.text('Save your changes before approving this transfer.'), findsOneWidget);
      expect(find.text('Approve transfer'), findsNothing);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.text('9'), findsOneWidget);
    });

    testWidgets('loads and displays every field from the saved header and line', (tester) async {
      stubExistingDraft();

      await pumpApp(
        tester,
        const StockTransferEntryScreen(editTransferNo: 'ST-001', editTransferDate: '2026-07-01'),
        overrides: overrides(),
        session: testSession(),
      );
      await tester.pumpAndSettle();

      final header = _readHeader(tester, find.byType(StockTransferEntryScreen));
      expect(header?.title, 'Stock Transfer · ST-001');
      expect(header?.subtitle, 'Draft');
      expect(find.text('Main Warehouse'), findsOneWidget);
      expect(find.text('Branch Store'), findsOneWidget);
      expect(find.text('Original remarks'), findsOneWidget);
      expect(find.textContaining('Widget A'), findsWidgets);
      expect(find.text('Piece'), findsOneWidget);
      expect(find.text('Line remark'), findsOneWidget);
      // _TransferLineRow's qtyPackCtrl always formats with toStringAsFixed(2).
      expect(find.text('10.00'), findsOneWidget);
      expect(find.text('Save Draft'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
    });

    testWidgets('editing remarks and saving calls the repository with the updated payload', (tester) async {
      stubExistingDraft();
      when(() => mockRepo.save(
            header: any(named: 'header'),
            lines: any(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            charges: any(named: 'charges'),
            userId: any(named: 'userId'),
          )).thenAnswer((_) async => 'ST-001');
      when(() => mockRepo.cacheTransferLocally(
            effectiveTransferNo: any(named: 'effectiveTransferNo'),
            header: any(named: 'header'),
            lines: any(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            charges: any(named: 'charges'),
          )).thenAnswer((_) async {});

      await pumpApp(
        tester,
        const StockTransferEntryScreen(editTransferNo: 'ST-001', editTransferDate: '2026-07-01'),
        overrides: overrides(),
        session: testSession(),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.text('Original remarks'), 'Updated remarks');
      await tester.tap(find.text('Save Draft'));
      await _pumpBriefly(tester);

      final captured = verify(() => mockRepo.save(
            header: captureAny(named: 'header'),
            lines: captureAny(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            charges: any(named: 'charges'),
            userId: any(named: 'userId'),
          )).captured;
      final header = captured[0] as Map<String, dynamic>;
      final lines = captured[1] as List<Map<String, dynamic>>;

      expect(header['from_location_id'], 'loc-001');
      expect(header['to_location_id'], 'loc-002');
      expect(header['remarks'], 'Updated remarks');
      expect(header['against_request'], false);
      expect(lines, hasLength(1));
      expect(lines.first['product_id'], 'prod-001');
      expect(lines.first['qty_pack'], 10.0);
      expect(lines.first['base_qty'], 10.0);

      expect(find.text('Stock Transfer ST-001 saved.'), findsOneWidget);
    });
  });

  // Every prior test batch (Phase 4/5) deliberately excluded driving
  // SakalAutocomplete through real user interaction (type -> see filtered
  // options -> tap one) — this extends the pattern proven on Stock Transfer
  // Request's own pilot group to this screen's Product field, DIRECT mode
  // only (AGAINST_REQUEST mode is a separate, out-of-scope work stream).
  group('Product autocomplete interaction (real search + select)', () {
    Finder fieldInCard(String label, Finder Function() matcher) => find.descendant(
          of: find.ancestor(of: _findFieldLabel(label), matching: find.byType(SakalFieldCard)).first,
          matching: matcher(),
        );

    void stubProductSearch({String tracking = 'NONE'}) {
      when(() => mockRepo.getProductsForPicker(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            search: any(named: 'search'),
            lookup: any(named: 'lookup'),
          )).thenAnswer((_) async => [
            {
              'id': 'prod-001',
              'product_code': 'WID-A',
              'product_name': 'Widget A',
              'base_uom_id': 'uom-001',
              'tracking_type': tracking,
              'uom': {'description': 'Piece'},
            },
          ]);
    }


    void stubTransferSave() {
      when(() => mockRepo.save(
            header: any(named: 'header'),
            lines: any(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            charges: any(named: 'charges'),
            userId: any(named: 'userId'),
          )).thenAnswer((_) async => 'ST-002');
      when(() => mockRepo.cacheTransferLocally(
            effectiveTransferNo: any(named: 'effectiveTransferNo'),
            header: any(named: 'header'),
            lines: any(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            charges: any(named: 'charges'),
          )).thenAnswer((_) async {});
    }

    Future<void> pickWidget(WidgetTester tester) async {
      await tester.tap(find.text('Find or add product'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('mobile_product_search')), 'Widget');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Widget A'));
      await tester.pumpAndSettle();
    }

    testWidgets('phone search cancels without a blank line and keeps the item on rotation', (tester) async {
      _useMobileViewport(tester);
      tester.view.physicalSize = const Size(320, 640);
      stubProductSearch();
      await pumpApp(tester, const TouchLayoutScope(enabled: true, child: StockTransferEntryScreen()),
          overrides: overrides(), session: testSession());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Scan barcode'), findsNothing);
      await tester.tap(find.text('Find or add product'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('Items · 0'), findsOneWidget);
      await pickWidget(tester);
      expect(find.text('Piece'), findsOneWidget);
      final qty = find.byKey(const Key('transfer_pack_prod-001'));
      await tester.enterText(qty, '12');
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('save_transfer')), findsNothing);
      tester.view.resetViewInsets();
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(find.text('[WID-A] Widget A'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.byKey(const Key('save_transfer')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('manual search still works with barcode on and opens serial allocation', (t) async {
      _useMobileViewport(t);
      t.view.physicalSize = const Size(390, 844);
      stubProductSearch(tracking: 'SERIAL');
      when(() => mockRepo.getAvailableSerials(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId'),
            locationId: 'loc-001', productId: 'prod-001',
          )).thenAnswer((_) async => [{'serial_no': 'S-1'}]);
      await pumpApp(t, const StockTransferEntryScreen(), overrides: overrides(),
          session: testSession().copyWith(enableBarcode: true, enablePartNumber: true, qtyEntryMode: 'PACK_ONLY'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Scan barcode'), findsOneWidget);
      await pickWidget(t);
      expect(find.text('Qty loose'), findsNothing);
      expect(find.text('S-1'), findsOneWidget);
      await t.enterText(find.byKey(const Key('transfer_pack_prod-001')), '1');
      await t.pumpAndSettle();
      expect(find.textContaining('must match the transfer quantity'), findsOneWidget);
      await t.ensureVisible(find.text('S-1'));
      await t.tap(find.text('S-1'));
      await t.pumpAndSettle();
      expect(find.textContaining('must match the transfer quantity'), findsNothing);
    });

    testWidgets('batch selection, cross-group price and charge are kept on a Direct draft', (t) async {
      _useMobileViewport(t);
      stubProductSearch(tracking: 'BATCH_WITH_EXPIRY');
      stubTransferSave();
      when(() => mockRepo.getLocations(clientId: any(named: 'clientId'), companyId: any(named: 'companyId')))
          .thenAnswer((_) async => const [
            {'id': 'loc-001', 'location_name': 'Main Warehouse', 'group_id': 'g1'},
            {'id': 'loc-002', 'location_name': 'Branch Store', 'group_id': 'g2'},
          ]);
      when(() => mockRepo.getInterLocationModel(
          clientId: any(named: 'clientId'), companyId: any(named: 'companyId'))).thenAnswer((_) async => 'INTER_ENTITY');
      when(() => mockRepo.getAvailableBatches(
          clientId: any(named: 'clientId'), companyId: any(named: 'companyId'),
          locationId: 'loc-001', productId: 'prod-001')).thenAnswer((_) async => [
            {'batch_no': 'B-1', 'expiry_date': '2028-12-01', 'balance': 4},
          ]);
      when(() => mockRepo.getAdditionalCharges(
          clientId: any(named: 'clientId'), companyId: any(named: 'companyId'))).thenAnswer((_) async => [
            {'id': 'freight', 'charge_name': 'Freight', 'default_gl_account_id': 'gl-1'},
          ]);
      await pumpApp(t, const StockTransferEntryScreen(), overrides: overrides(), session: testSession());
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('transfer_to')));
      await t.pumpAndSettle();
      await t.tap(find.text('Branch Store'));
      await t.pumpAndSettle();
      await pickWidget(t);
      expect(find.textContaining('B-1'), findsOneWidget);
      Future<void> fill(String label, String value) async {
        final field = find.widgetWithText(TextFormField, label);
        await t.ensureVisible(field);
        await t.enterText(field, value);
        await t.pumpAndSettle();
      }
      await fill('Qty pack', '2');
      await fill('Sales price', '15');
      await fill('Base quantity', '2');
      for (final label in ['Additional charges', 'Add charge', 'Freight']) {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }
      await fill('Add amount', '3');
      await t.tap(find.byKey(const Key('save_transfer')));
      await t.pumpAndSettle();
      final saved = verify(() => mockRepo.save(
            header: any(named: 'header'), lines: captureAny(named: 'lines'),
            batches: captureAny(named: 'batches'), serials: any(named: 'serials'),
            charges: captureAny(named: 'charges'), userId: any(named: 'userId'),
          )).captured;
      expect(saved[0].single['sales_price'], 15);
      expect(saved[1].single['batch_no'], 'B-1');
      expect(saved[1].single['base_qty'], 2);
      expect(saved[2].single['amount'], 3);
    });

    testWidgets('Against request locks the source, destination and products and checks base units', (t) async {
      _useMobileViewport(t);
      t.view.physicalSize = const Size(390, 844);
      when(() => mockRepo.getFulfillableRequests(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId'), fromLocationId: 'loc-001',
          )).thenAnswer((_) async => [
            {'request_no': 'REQ-1', 'request_date': '2026-06-08', 'to_location_id': 'loc-002'},
          ]);
      when(() => mockRepo.getRequestLines(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId'),
            requestNo: 'REQ-1', requestDate: '2026-06-08',
          )).thenAnswer((_) async => [
            {
              'serial_no': 3, 'product_id': 'prod-001', 'base_qty': 15, 'transferred_qty': 2,
              'product': {'product_code': 'WID-A', 'product_name': 'Widget A'},
              'uom': {'description': 'Case'}, 'uom_id': 'case', 'uom_conversion_factor': 6,
            },
          ]);
      await pumpApp(t, const StockTransferEntryScreen(), overrides: overrides(),
          session: testSession().copyWith(enableBarcode: true));
      await t.pumpAndSettle();
      for (final label in ['Direct', 'Against request', 'Choose request', 'REQ-1']) {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
      }
      expect(find.byTooltip('Scan barcode'), findsNothing);
      expect(find.byTooltip('Remove item'), findsNothing);
      expect(find.text('Find or add product'), findsNothing);
      expect(find.text('Branch Store'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1.0'), findsOneWidget);
      await t.tap(find.byKey(const Key('transfer_to')));
      await t.pumpAndSettle();
      expect(find.text('To location'), findsNothing);
      await t.enterText(find.byKey(const Key('transfer_pack_prod-001')), '3');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('save_transfer')));
      await t.pumpAndSettle();
      expect(find.textContaining('cannot exceed'), findsOneWidget);
      await t.pump(const Duration(seconds: 16));
      await t.pumpAndSettle();
      expect(find.text('Check stock transfer'), findsNothing);
      stubTransferSave();
      await t.enterText(find.byKey(const Key('transfer_pack_prod-001')), '2');
      await t.pump();
      await t.tap(find.byKey(const Key('save_transfer')));
      await t.pumpAndSettle();
      final saved = verify(() => mockRepo.save(
            header: captureAny(named: 'header'), lines: captureAny(named: 'lines'),
            batches: any(named: 'batches'), serials: any(named: 'serials'),
            charges: any(named: 'charges'), userId: any(named: 'userId'),
          )).captured;
      expect(saved.first['source_request_no'], 'REQ-1');
      expect(saved.first['to_location_id'], 'loc-002');
      expect(saved.last.single['source_request_line_serial'], 3);
      expect(saved.last.single['base_qty'], 13);
    });

    testWidgets('typed pack barcode and repeat offline save keep a single pending transfer', (t) async {
      _useMobileViewport(t);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final local = StockTransferLocalDs(db);
      final engine = SyncEngine(db);
      when(() => mockRepo.getProductsForPicker(
            clientId: any(named: 'clientId'), companyId: any(named: 'companyId'),
            search: any(named: 'search'), lookup: any(named: 'lookup'),
          )).thenAnswer((call) async {
        final lookup = call.namedArguments[#lookup] as ProductLookup;
        if (!lookup.barcodes || !lookup.exact || call.namedArguments[#search] != '00012') return [];
        return [{
          'id': 'prod-001', 'product_code': 'WA', 'product_name': 'Widget A', 'matched_barcode': '00012',
          'matched_uom_id': 'case', 'matched_uom_label': 'Case', 'matched_uom_conversion_factor': 6,
        }];
      });
      when(() => mockRepo.cacheTransferLocally(
            effectiveTransferNo: any(named: 'effectiveTransferNo'), header: any(named: 'header'),
            lines: any(named: 'lines'), batches: any(named: 'batches'), serials: any(named: 'serials'),
            charges: any(named: 'charges'),
          )).thenAnswer((call) {
        final args = call.namedArguments;
        return local.cacheFromMaps(args[#effectiveTransferNo], args[#header], args[#lines],
            args[#batches], args[#serials], args[#charges]);
      });
      await pumpApp(t, const StockTransferEntryScreen(), overrides: overrides(engine: engine),
          session: testSession(offlineMode: true).copyWith(enableBarcode: true));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('transfer_to')));
      await t.pumpAndSettle();
      await t.tap(find.text('Branch Store'));
      await t.pumpAndSettle();
      await t.tap(find.text('Find or add product'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('mobile_product_search')), '00012');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(find.textContaining('00012'), findsOneWidget);
      for (final qty in ['2', '3']) {
        await t.enterText(find.byKey(const Key('transfer_pack_prod-001')), qty);
        await t.pump();
        await t.tap(find.byKey(const Key('save_transfer')));
        await t.pumpAndSettle();
        expect(find.text('Approve'), findsNothing);
      }
      final pending = await db.select(db.pendingSyncQueue).getSingle();
      final saved = jsonDecode(pending.payload);
      expect(saved['p_header']['transfer_no'], isNull);
      final line = saved['p_lines'].single;
      expect(line['barcode'], '00012');
      expect(line['uom_id'], 'case');
      expect(line['base_qty'], 18);
      final cached = await db.select(db.stockTransferLinesCache).getSingle();
      expect(cached.transferNo, pending.documentId);
      expect(cached.baseQty, 18);
    });

    testWidgets('selecting a product via autocomplete then saving includes it in the payload', (tester) async {
      stubProductSearch();
      stubTransferSave();
      await pumpApp(tester, const StockTransferEntryScreen(), overrides: overrides(), session: testSession());
      await tester.pumpAndSettle();

      // From Location already defaults to session.locationId ('loc-001') —
      // only To Location needs picking.
      final toLocationDropdown = fieldInCard('To Location', () => find.byType(DropdownButtonFormField<String>));
      await tester.tap(toLocationDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Branch Store').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Line'));
      await tester.pumpAndSettle();

      // Desktop viewport (no _useMobileViewport here — this test taps
      // Save Draft, which only the desktop TopBar-actions path is proven
      // against). Per-line SakalFieldCard labels are gated
      // `showLabel: isMobile`, so fieldInCard() can't anchor on them —
      // locate the line's fields by widget type/position instead.
      // Product is the line's only SakalAutocomplete.
      final productField = find.descendant(
        of: find.byType(SakalAutocomplete<Map<String, dynamic>>),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(productField, 'Widget');
      await tester.pumpAndSettle();
      // Select via Enter, never a tap on the option itself.
      // SakalAutocomplete's options overlay uses OverflowBox(maxWidth: 900)
      // to break out of RawAutocomplete's own narrower ambient constraint,
      // so an option's painted box can sit partly outside the region that
      // actually hit-tests — tester.tap() then computes a center that lands
      // on whatever is underneath and onSelected never fires (and
      // warnIfMissed:false only silences the warning, it does NOT make the
      // tap land). The widget's own documented keyboard navigation is
      // reliable instead: a freshly-populated options list always
      // pre-highlights index 0 (see _highlighted in sakal_autocomplete.dart),
      // and every fixture here returns exactly one match, so Enter selects
      // it directly, sidestepping the overlay hit-test entirely.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Same label-gating limitation as Product above. Within the line's
      // own Row the TextFormFields are, in order: Product, Qty Pack, Qty
      // Loose, Remarks — Unit is a read-only SakalFieldCard (plain Text,
      // not a field) and barcode is off by default, so Qty Pack is index 1.
      final lineRow = find.ancestor(
        of: find.byType(SakalAutocomplete<Map<String, dynamic>>),
        matching: find.byType(Row),
      ).first;
      final qtyField = find.descendant(of: lineRow, matching: find.byType(TextFormField)).at(1);
      await tester.enterText(qtyField, '5');
      await tester.pump();

      await tester.tap(find.text('Save Draft'));
      await _pumpBriefly(tester);

      final captured = verify(() => mockRepo.save(
            header: captureAny(named: 'header'),
            lines: captureAny(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            charges: any(named: 'charges'),
            userId: any(named: 'userId'),
          )).captured;
      final header = captured[0] as Map<String, dynamic>;
      final lines = captured[1] as List<Map<String, dynamic>>;

      expect(header['from_location_id'], 'loc-001');
      expect(header['to_location_id'], 'loc-002');
      expect(lines, hasLength(1));
      expect(lines.first['product_id'], 'prod-001');
      expect(lines.first['qty_pack'], 5.0);
      expect(lines.first['base_qty'], 5.0);

      expect(find.text('Stock Transfer ST-002 saved.'), findsOneWidget);
    });
  });
}
