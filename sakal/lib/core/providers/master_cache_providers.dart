import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/app_database.dart';
import '../database/datasources/generic_lookup_local_ds.dart';
import '../database/datasources/accounts_local_ds.dart';
import '../network/dio_client.dart';
import 'session_provider.dart';

// Non-autoDispose: lives for the app lifetime, rebuilds when session changes.
// All providers watch sessionProvider so a company switch triggers an automatic
// re-fetch with the new client_id / company_id.

// Shared offline/online branch for simple reference-data lookups, backed by
// GenericLookupCache. Offline + no prior sync for this cacheKey => empty list
// (not an error) — same "transaction/reference browsing isn't guaranteed
// offline, only what's already been seen or created is" rationale used
// throughout the offline rollout.
Future<List<Map<String, dynamic>>> _cachedFetch({
  required Ref ref,
  required String cacheKey,
  required bool offlineMode,
  bool replaceAll = false,
  required String clientId,
  required String companyId,
  required Future<List<Map<String, dynamic>>> Function() fetchRemote,
}) async {
  if (offlineMode && !kIsWeb) {
    final local = GenericLookupLocalDs(ref.watch(appDatabaseProvider));
    return local.getLookups(cacheKey: cacheKey, clientId: clientId, companyId: companyId);
  }
  final rows = await fetchRemote();
  if (!kIsWeb) {
    final local = GenericLookupLocalDs(ref.read(appDatabaseProvider));
    if (replaceAll) {
      await local.replaceLookups(
        cacheKey: cacheKey, rows: rows, clientId: clientId, companyId: companyId,
      );
      return rows;
    }
    unawaited(local.upsertLookups(
      cacheKey: cacheKey, rows: rows, idOf: (r) => r['id'] as String,
      clientId: clientId, companyId: companyId,
    ));
  }
  return rows;
}

final locationsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  return _cachedFetch(
    ref: ref, cacheKey: 'LOCATIONS', offlineMode: session.offlineMode,
    clientId: session.clientId, companyId: session.companyId,
    fetchRemote: () async {
      final res = await DioClient.instance.get('/ric_locations', queryParameters: {
        'client_id':  'eq.${session.clientId}',
        'company_id': 'eq.${session.companyId}',
        'is_active':  'eq.true',
        'is_deleted': 'eq.false',
        'select':     'id,location_name,location_short',
        'order':      'location_name.asc',
      });
      return List<Map<String, dynamic>>.from(res.data as List);
    },
  );
});

// Same shape as locationsProvider, but only the locations this user may post
// to (v_user_accessible_locations: every location for an "all locations"
// user, otherwise their assigned ones — migration 241). Use it for any field
// naming the location a document is booked at; keep locationsProvider for
// fields that may point anywhere (e.g. a transfer's destination) and setup.
final accessibleLocationsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  return _cachedFetch(
    ref: ref, cacheKey: 'ACCESSIBLE_LOCATIONS_${session.userId}',
    offlineMode: session.offlineMode, replaceAll: true,
    clientId: session.clientId, companyId: session.companyId,
    fetchRemote: () async {
      final res = await DioClient.instance.get('/v_user_accessible_locations', queryParameters: {
        'client_id':  'eq.${session.clientId}',
        'company_id': 'eq.${session.companyId}',
        'select':     'id,location_name,location_short',
        'order':      'location_name.asc',
      });
      return List<Map<String, dynamic>>.from(res.data as List);
    },
  );
});

/// Narrows a screen's own location list (which may carry extra columns such
/// as group_id) to the ids in [accessible] — accessibleLocationsProvider's
/// result.
List<Map<String, dynamic>> onlyAccessibleLocations(
    List<Map<String, dynamic>> all, List<Map<String, dynamic>> accessible) {
  final allowed = accessible.map((l) => l['id']).toSet();
  return all.where((l) => allowed.contains(l['id'])).toList();
}

// Native offline sessions have no PostgREST connection. Use one company
// snapshot for all three currencies and never guess a missing base currency.
final _offlineCurrencyConfig = FutureProvider<Map<String, dynamic>>((ref) async {
  final session = ref.watch(sessionProvider)!;
  final rows = await GenericLookupLocalDs(ref.watch(appDatabaseProvider)).getLookups(
    cacheKey: 'COMPANY_CURRENCY_CONFIG',
    clientId: session.clientId, companyId: session.companyId,
  );
  final row = rows.where((r) => r['id'] == session.companyId).firstOrNull;
  if (row == null || (row['base_currency'] as String? ?? '').isEmpty ||
      (row['local_currency'] as String? ?? '').isEmpty) {
    throw StateError('Go online and sync Locations & Currencies before working offline.');
  }
  return row;
});

final baseCurrencyProvider = FutureProvider<String>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return '';
  if (session.offlineMode && !kIsWeb) {
    final row = await ref.watch(_offlineCurrencyConfig.future);
    return row['base_currency'] as String;
  }
  final res = await DioClient.instance.get('/ric_companies', queryParameters: {
    'id':     'eq.${session.companyId}',
    'select': 'base_currency',
    'limit':  '1',
  });
  final list = List<Map<String, dynamic>>.from(res.data as List);
  return list.isNotEmpty ? (list.first['base_currency'] as String? ?? '') : '';
});

final localCurrencyProvider = FutureProvider<String>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return '';
  if (session.offlineMode && !kIsWeb) {
    final row = await ref.watch(_offlineCurrencyConfig.future);
    return row['local_currency'] as String;
  }
  final res = await DioClient.instance.get('/ric_companies', queryParameters: {
    'id':     'eq.${session.companyId}',
    'select': 'local_currency',
    'limit':  '1',
  });
  final list = List<Map<String, dynamic>>.from(res.data as List);
  return list.isNotEmpty ? (list.first['local_currency'] as String? ?? '') : '';
});

/// Currency code a cash sale (Quick Invoice, POS) is raised in, from
/// ric_companies.cash_sale_currency (migration 251): BASE → base currency,
/// LOCAL → local currency. Falls back to local (the pre-251 behaviour) if the
/// setting can't be read.
final cashSaleCurrencyProvider = FutureProvider<String>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return '';
  if (session.offlineMode && !kIsWeb) {
    final row = await ref.watch(_offlineCurrencyConfig.future);
    return row[row['cash_sale_currency'] == 'BASE' ? 'base_currency' : 'local_currency'] as String;
  }
  final res = await DioClient.instance.get('/ric_companies', queryParameters: {
    'id':     'eq.${session.companyId}',
    'select': 'base_currency,local_currency,cash_sale_currency',
    'limit':  '1',
  });
  final list = List<Map<String, dynamic>>.from(res.data as List);
  if (list.isEmpty) return '';
  final row = list.first;
  return row['cash_sale_currency'] == 'BASE'
      ? (row['base_currency'] as String? ?? '')
      : (row['local_currency'] as String? ?? '');
});

// Company-level "is Serial tracking used at all" signal — a cheap existence
// check, not a per-report row scan. Used by the Reporting Engine
// (sakal_report_screen.dart) to hide a report's own Serial No column when
// the company has no serial-tracked products configured at all, same
// convention as enable_barcode already gates the Barcode column, but
// tracking_type is a per-product attribute (see CLAUDE.md's own note) with
// no company-level toggle of its own — this is that missing "does the
// company use this at all" signal, derived rather than stored.
final hasSerialTrackedProductsProvider = FutureProvider<bool>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return false;
  final res = await DioClient.instance.get('/rim_products', queryParameters: {
    'tracking_type': 'eq.SERIAL',
    'is_deleted':    'eq.false',
    'select':        'id',
    'limit':         '1',
  });
  return List<Map<String, dynamic>>.from(res.data as List).isNotEmpty;
});

// The company's real chosen accounting standard (rim_accounting_setup,
// set once via the Accounting Setup screen) — 'INDIAN' or 'OHADA'. Every
// place that inserts a new rim_accounts row must read this instead of
// hardcoding 'OHADA' (real bug found live: Customer Master, Supplier
// Master, Chart of Accounts, and fn_convert_prospect_to_customer all
// hardcoded the literal regardless of what the company actually chose
// at setup). Falls back to 'OHADA' only if no setup row exists yet
// (shouldn't happen once past onboarding), matching this provider's own
// established scalar-lookup shape (baseCurrencyProvider/localCurrencyProvider).
final accountingStdProvider = FutureProvider<String>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return 'OHADA';
  final res = await DioClient.instance.get('/rim_accounting_setup', queryParameters: {
    'client_id':  'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'select':     'accounting_std',
    'limit':      '1',
  });
  final list = List<Map<String, dynamic>>.from(res.data as List);
  return list.isNotEmpty ? (list.first['accounting_std'] as String? ?? 'OHADA') : 'OHADA';
});

final currenciesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  return _cachedFetch(
    ref: ref, cacheKey: 'CURRENCIES', offlineMode: session.offlineMode,
    clientId: session.clientId, companyId: session.companyId,
    fetchRemote: () async {
      final res = await DioClient.instance.get('/rim_currencies', queryParameters: {
        'client_id':  'eq.${session.clientId}',
        'company_id': 'eq.${session.companyId}',
        'is_active':  'eq.true',
        'select':     'id,currency_id,currency_name,rate_decimal_places',
        'order':      'currency_id.asc',
      });
      return List<Map<String, dynamic>>.from(res.data as List);
    },
  );
});

final paymentModesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  final res = await DioClient.instance.get('/rim_payment_modes', queryParameters: {
    'is_active':  'eq.true',
    'is_deleted': 'eq.false',
    'select':     'payment_mode_code,payment_mode_name',
    'or':         '(is_system.eq.true,and(client_id.eq.${session.clientId},'
                  'company_id.eq.${session.companyId}))',
    'order':      'payment_mode_name.asc',
  });
  return List<Map<String, dynamic>>.from(res.data as List);
});

// Loads accounts available for voucher entry: all posting-allowed accounts
// plus all Customer and Supplier accounts (which may have posting_allowed=false
// if created before the flag was enforced). Shared across screens — this is
// also the offline picker source for Finance Voucher and Purchase Order.
//
// Offline: served from AccountsCache (Drift, mobile/desktop only — no Drift
// on Flutter Web, so web sessions must always be online). Online: fetched
// from PostgREST, then opportunistically cached so the next offline session
// has this data. (Drift is unavailable on web, hence the kIsWeb guard.)
final accountsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];

  if (session.offlineMode && !kIsWeb) {
    final local = AccountsLocalDs(ref.watch(appDatabaseProvider));
    return local.getAccounts(clientId: session.clientId, companyId: session.companyId);
  }

  // Queries v_rim_accounts_with_parent (migration 134), not rim_accounts
  // directly — parent_name is resolved server-side via a plain SQL join,
  // not a PostgREST embed. Both embed-hint forms for the self-referencing
  // rim_accounts!parent_id relationship failed live (found 2026-08-16):
  // the column-name hint resolved to the reverse (children) relationship;
  // the FK-constraint-name hint (independently verified correct via
  // pg_constraint) was rejected outright by PostgREST even after a schema
  // cache reload. A view sidesteps embedding resolution entirely — by the
  // time PostgREST sees it, parent_name is just a regular scalar column.
  // Every account, in pages. A single 500-row request used to leave any
  // ledger past the 500th (by code) unpickable anywhere in the app, and
  // customers and suppliers alone can exceed that.
  const page = 1000;
  final accounts = <Map<String, dynamic>>[];
  while (true) {
    final res = await DioClient.instance.get('/v_rim_accounts_with_parent', queryParameters: {
      'client_id':  'eq.${session.clientId}',
      'company_id': 'eq.${session.companyId}',
      'is_deleted': 'eq.false',
      'is_active':  'eq.true',
      'or':         '(posting_allowed.eq.true,'
                    'account_nature.eq.Customer,'
                    'account_nature.eq.Supplier)',
      'select':     'id,account_code,account_name,account_nature,posting_allowed,parent_name,'
                    'rim_currencies!account_currency_id(currency_id)',
      'order':      'account_code.asc,id.asc',
      'limit':      '$page',
      'offset':     '${accounts.length}',
    });
    final batch = List<Map<String, dynamic>>.from(res.data as List);
    accounts.addAll(batch);
    if (batch.length < page) break;
  }

  // Defensive normalization: a to-one PostgREST embed (rim_currencies) is
  // expected to come back as an object or null, but returns a LIST if the
  // embed relationship becomes ambiguous. Sanitize once here, at the
  // source, so every current and future consumer of this shared provider
  // gets a guaranteed Map-or-null — never has to defensively re-check this
  // itself, and never crashes on an unguarded `as Map<String, dynamic>?`.
  // Also wraps the view's flat `parent_name` into the same
  // `account['parent']['account_name']` shape every consumer already reads
  // (FinanceAccountPicker, Opening Balance, etc.) — zero consumer changes.
  for (final a in accounts) {
    final currRel = a['rim_currencies'];
    if (currRel is List) a['rim_currencies'] = currRel.isNotEmpty ? currRel.first as Map<String, dynamic>? : null;
    final parentName = a['parent_name'] as String?;
    if (parentName != null) a['parent'] = {'account_name': parentName};
  }

  if (!kIsWeb) {
    final local = AccountsLocalDs(ref.read(appDatabaseProvider));
    unawaited(local.upsertAccounts(accounts, clientId: session.clientId, companyId: session.companyId));
  }

  return accounts;
});

// Purchase-applicable tax groups (id, group_code, group_name) — shared by
// Chart of Accounts' own default-tax-group picker and Expense Voucher's
// per-line Tax Group picker. Every other module that needs tax groups
// (PO/GRN/Sales Invoice/...) fetches them via its own datasource method
// with this identical query shape — added here as one shared provider
// instead of a third/fourth duplicate now that two new call sites need it
// at once.
final taxGroupsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  return _cachedFetch(
    ref: ref, cacheKey: 'TAX_GROUPS', offlineMode: session.offlineMode,
    clientId: session.clientId, companyId: session.companyId,
    fetchRemote: () async {
      final res = await DioClient.instance.get('/rim_tax_groups', queryParameters: {
        'client_id':  'eq.${session.clientId}',
        'company_id': 'eq.${session.companyId}',
        'is_deleted': 'eq.false',
        'is_active':  'eq.true',
        'or':         '(applicable_on.eq.PURCHASE,applicable_on.eq.BOTH)',
        'select':     'id,group_code,group_name',
        'order':      'group_name.asc',
      });
      return List<Map<String, dynamic>>.from(res.data as List);
    },
  );
});

// All company details needed for printing (logo, address, tax fields).
// Fetched on demand (when Print is pressed) and cached for the session.
final companyDetailsProvider = FutureProvider<Map<String, dynamic>?>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return null;
  final res = await DioClient.instance.get('/ric_companies', queryParameters: {
    'id':     'eq.${session.companyId}',
    'select': 'company_name,address,landline_no,email,country,'
              'state_name,city_name,pin_zip_code,website,logo,'
              'logo_width_inch,logo_height_inch,'
              'tax_1_label,tax_1_value,tax_2_label,tax_2_value,'
              'tax_3_label,tax_3_value,tax_4_label,tax_4_value',
    'limit':  '1',
  });
  final list = List<Map<String, dynamic>>.from(res.data as List);
  return list.isNotEmpty ? list.first : null;
});

// Governs whether a Finance voucher screen shows a Location picker at all —
// SIMPLE (the default) means one company-wide P&L/Balance Sheet, so location
// is just record-keeping and every screen keeps silently inheriting
// session.locationId as before. Only INTER_ENTITY (each location group is
// its own entity with its own books) makes the choice actually matter.
// Defaults to 'SIMPLE' on no-session/fetch failure — the fail-safe that
// keeps every consuming screen behaving exactly as it does today.
final interLocationModelProvider = FutureProvider<String>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return 'SIMPLE';
  final res = await DioClient.instance.get('/ric_companies', queryParameters: {
    'id': 'eq.${session.companyId}', 'select': 'inter_location_model', 'limit': '1',
  });
  final list = List<Map<String, dynamic>>.from(res.data as List);
  return (list.isNotEmpty ? list.first['inter_location_model'] as String? : null) ?? 'SIMPLE';
});

// v_user_accessible_locations (127_sales_register_report.sql) already scopes
// by ric_user_location_access — zero active rows for this user = every
// location; any active rows = only those. Reused as-is rather than a second
// query, same convention Sales Register's own Location filter relies on.
final userAccessibleLocationsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  final res = await DioClient.instance.get('/v_user_accessible_locations', queryParameters: {
    'select': 'id,location_name', 'order': 'location_name.asc',
  });
  return List<Map<String, dynamic>>.from(res.data as List);
});

// Location groups for the current company — used by the Opening Balance
// screen's group picker (required under INTER_ENTITY) and any future
// group-scoped screen. Plain table fetch, no offline branch (setup/master
// data, same online-only convention as accountLinkSetup/taxGroupsProvider).
final locationGroupsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  final res = await DioClient.instance.get('/ric_location_groups', queryParameters: {
    'client_id':  'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_deleted': 'eq.false',
    'select':     'id,group_code,group_name',
    'order':      'group_name.asc',
  });
  return List<Map<String, dynamic>>.from(res.data as List);
});

// Financial years for the current company — used by the Opening Balance
// screen's FY picker. Most-recent-first so the active/newest FY defaults
// to the top of the dropdown.
final financialYearsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  final res = await DioClient.instance.get('/rim_financial_years', queryParameters: {
    'client_id':  'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'select':     'id,fy_name,fy_start_date,fy_end_date,is_active,is_closed',
    'order':      'fy_start_date.desc',
  });
  return List<Map<String, dynamic>>.from(res.data as List);
});

// Includes country_code because ChartOfAccounts needs it for division/city lookups.
// Customer and Supplier screens ignore the extra field — it's harmless.
final countriesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session == null) return [];
  return _cachedFetch(
    ref: ref, cacheKey: 'COUNTRIES', offlineMode: session.offlineMode,
    clientId: session.clientId, companyId: session.companyId,
    fetchRemote: () async {
      final res = await DioClient.instance.get('/rim_countries', queryParameters: {
        'client_id':  'eq.${session.clientId}',
        'company_id': 'eq.${session.companyId}',
        'select':     'id,country_name,country_code,is_active',
        'order':      'country_name.asc',
      });
      return List<Map<String, dynamic>>.from(res.data as List);
    },
  );
});
