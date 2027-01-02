import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/finance/data/models/exchange_rate_model.dart';
import 'package:sakal/features/finance/domain/repositories/exchange_rate_repository.dart';
import 'package:sakal/features/finance/presentation/providers/exchange_rate_providers.dart';
import 'package:sakal/features/finance/presentation/screens/exchange_rate_screen.dart';

import 'finance_touch_helpers.dart';

ExchangeRateModel _rate(String to, double exchange, {String location = 'loc-001'}) => ExchangeRateModel.fromJson({
      'id': '$location-$to',
      'client_id': 'c',
      'company_id': 'co',
      'location_id': location,
      'rate_date': '2027-01-01',
      'from_currency': 'USD',
      'to_currency': to,
      'buying_rate': exchange - 10,
      'selling_rate': exchange + 10,
      'exchange_rate': exchange,
    });

class _Repo extends Fake implements ExchangeRateRepository {
  List<ExchangeRateModel> today = [];
  List<Map<String, dynamic>>? saved;
  int copies = 0;
  String? failedLocation;
  bool failLoads = false;
  final locationsLoaded = <String>[];
  final datesLoaded = <String>[];

  @override
  Future<List<ExchangeRateModel>> getRates(
      {required String clientId, required String companyId, required String locationId, required String rateDate}) async {
    locationsLoaded.add(locationId);
    datesLoaded.add(rateDate);
    if (failLoads || locationId == failedLocation) throw Exception('Simulated store outage');
    return today;
  }

  @override
  Future<List<ExchangeRateModel>> getPreviousRates(
          {required String clientId,
          required String companyId,
          required String locationId,
          required String beforeDate}) async =>
      [_rate('CDF', 2800)];

  @override
  Future<void> saveRates(List<Map<String, dynamic>> payload) async => saved = payload;

  @override
  Future<List<ExchangeRateModel>> getRatesForDate(
          {required String clientId, required String companyId, required String rateDate}) async =>
      today;

  @override
  Future<Map<String, dynamic>> copyToLocations(
      {required String clientId,
      required String companyId,
      required String fromLocationId,
      required String rateDate,
      required List<String> toLocationIds,
      required bool skipExisting,
      required String userId}) async {
    copies++;
    return {'written': 2, 'skipped': 0, 'locations': toLocationIds.length};
  }
}

List<Override> _fixtures(_Repo repo, {bool edit = true}) => [
      exchangeRateRepositoryProvider.overrideWithValue(repo),
      touchMenu(RouteNames.exchangeRates, add: edit, edit: edit),
      locationsProvider.overrideWith((_) async => [
            {'id': 'loc-001', 'location_name': 'Central store'},
            {'id': 'loc-002', 'location_name': 'East store'},
          ]),
      currenciesProvider.overrideWith((_) async => [
            {'id': 'usd', 'currency_id': 'USD', 'currency_name': 'US Dollar'},
            {'id': 'cdf', 'currency_id': 'CDF', 'currency_name': 'Congolese franc'},
            {'id': 'zmw', 'currency_id': 'ZMW', 'currency_name': 'Kwacha'},
          ]),
      baseCurrencyProvider.overrideWith((_) async => 'USD'),
    ];

Future<void> _tap(WidgetTester t, String text, {bool last = true}) async {
  final f = last ? find.text(text).last : find.text(text).first;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('each currency shows its direction, and the base currency is not listed', (t) async {
    await startTouch(t, const ExchangeRateScreen(), _fixtures(_Repo()));
    expect(find.text('1 USD = ? CDF'), findsOneWidget);
    expect(find.text('1 USD = ? ZMW'), findsOneWidget);
    expect(find.text('1 USD = ? USD'), findsNothing);
    expect(find.text('0 of 2 currencies filled'), findsOneWidget);
  });

  testWidgets('a partly filled currency blocks the save instead of being skipped', (t) async {
    final repo = _Repo();
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo));
    await enterLabelled(t, 'Buying', '2790');
    await enterLabelled(t, 'Selling', '2810');
    await enterLabelled(t, 'Exchange', '2800');
    await enterLabelled(t, 'Buying', '25', index: 1);
    await _tap(t, 'Review');
    expect(find.textContaining('for ZMW, or clear them'), findsOneWidget);
    expect(find.text('Save rates'), findsNothing);
    await _tap(t, 'Back to editing');
    await enterLabelled(t, 'Buying', '', index: 1);
    await _tap(t, 'Review');
    await _tap(t, 'Save rates');
    expect(repo.saved!.single['to_currency'], 'CDF');
    expect(repo.saved!.single['exchange_rate'], 2800);
  });

  testWidgets('copying to other locations asks for unsaved edits to be saved first', (t) async {
    final repo = _Repo()..today = [_rate('CDF', 2800)];
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo));
    await enterLabelled(t, 'Exchange', '2850');
    await _tap(t, 'Copy to locations');
    expect(find.textContaining('Save the rates first'), findsOneWidget);
    await _tap(t, 'Close');
    expect(repo.copies, 0);
    await enterLabelled(t, 'Exchange', '2800.00');
    await _tap(t, 'Copy to locations');
    expect(find.textContaining('Copies the rates saved at Central store'), findsOneWidget);
  });

  testWidgets('copy previous date fills the form without saving', (t) async {
    final repo = _Repo();
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo));
    await _tap(t, 'Copy previous date');
    expect(t.widget<TextField>(labelled('Exchange').first).controller!.text, '2800.00');
    expect(repo.saved, isNull);
  });

  testWidgets('changing location reloads its rates and survives rotation', (t) async {
    final repo = _Repo();
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo));
    await _tap(t, 'Central store', last: false);
    await _tap(t, 'East store');
    expect(repo.locationsLoaded.last, 'loc-002');
    await enterLabelled(t, 'Exchange', '2801');
    await rotateTouch(t);
    expect(t.widget<TextField>(labelled('Exchange').first).controller!.text, '2801');
    expect(t.takeException(), isNull);
  });

  testWidgets('read-only users see rates but cannot edit or save', (t) async {
    final repo = _Repo()..today = [_rate('CDF', 2800)];
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo, edit: false));
    expect(labelled('Exchange'), findsNothing);
    expect(find.text('2800.00'), findsOneWidget);
    expect(find.text('Review'), findsNothing);
    expect(find.text('Copy previous date'), findsNothing);
  });

  testWidgets('a failed store switch cannot write old rates to a new store', (t) async {
    final repo = _Repo()
      ..today = [_rate('CDF', 2800)]
      ..failedLocation = 'loc-002';
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo));
    await _tap(t, 'Central store', last: false);
    await _tap(t, 'East store');
    expect(repo.locationsLoaded.last, 'loc-002');
    if (find.text('Review').evaluate().isNotEmpty) await _tap(t, 'Review');
    if (find.text('Save rates').evaluate().isNotEmpty) await _tap(t, 'Save rates');
    expect(repo.saved?.any((row) => row['location_id'] == 'loc-002') ?? false,
        isFalse, reason: 'East store never loaded');
  });

  testWidgets('after a failed switch, the old rates are gone and Retry loads the new store', (t) async {
    final repo = _Repo()
      ..today = [_rate('CDF', 2800)]
      ..failedLocation = 'loc-002';
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo));
    await _tap(t, 'Central store', last: false);
    await _tap(t, 'East store');
    expect(find.text('2800.00'), findsNothing);
    expect(find.text('Copy previous date'), findsOneWidget);
    await _tap(t, 'Copy previous date');
    expect(labelled('Exchange'), findsNothing, reason: 'nothing to copy into until the store loads');
    repo
      ..failedLocation = null
      ..today = [_rate('CDF', 2750, location: 'loc-002')];
    await _tap(t, 'Retry');
    expect(repo.locationsLoaded.last, 'loc-002');
    expect(t.widget<TextField>(labelled('Exchange').first).controller!.text, '2750.00');
    await _tap(t, 'Review');
    await _tap(t, 'Save rates');
    expect(repo.saved!.single['location_id'], 'loc-002');
    expect(repo.saved!.single['exchange_rate'], 2750);
  });

  testWidgets('a failed date change cannot save the earlier date\'s rates', (t) async {
    final repo = _Repo()..today = [_rate('CDF', 2800)];
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo));
    final firstDate = repo.datesLoaded.last;
    repo.failLoads = true;
    await _tap(t, 'Rate date', last: false);
    final day = DateTime.now().day == 15 ? '16' : '15';
    await t.tap(find.text(day).last);
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(repo.datesLoaded.last, isNot(firstDate));
    expect(find.text('Review'), findsNothing);
    expect(find.text('2800.00'), findsNothing);
    expect(repo.saved, isNull);
  });

  testWidgets('switching store with unsaved edits asks before discarding them', (t) async {
    final repo = _Repo()..today = [_rate('CDF', 2800)];
    await startTouch(t, const ExchangeRateScreen(), _fixtures(repo));
    await enterLabelled(t, 'Exchange', '2850');
    await _tap(t, 'Central store', last: false);
    await _tap(t, 'East store');
    expect(find.text('Discard unsaved rates?'), findsOneWidget);
    await _tap(t, 'Keep editing');
    expect(repo.locationsLoaded, ['loc-001']);
    expect(t.widget<TextField>(labelled('Exchange').first).controller!.text, '2850');
    await _tap(t, 'Central store', last: false);
    await _tap(t, 'East store');
    await _tap(t, 'Discard');
    expect(repo.locationsLoaded.last, 'loc-002');
  });
}
