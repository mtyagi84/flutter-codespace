import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../database/app_database.dart';
import '../database/datasources/offline_pricing_local_ds.dart';
import '../database/datasources/generic_lookup_local_ds.dart';
import '../database/datasources/accounts_local_ds.dart';
import '../database/datasources/pos_batch_serial_local_ds.dart';
import '../database/datasources/product_uom_local_ds.dart';
import '../database/datasources/tax_group_members_local_ds.dart';
import '../database/datasources/tax_rates_local_ds.dart';
import '../network/dio_client.dart';
import '../providers/session_provider.dart';
import '../../features/master/data/datasources/products_local_ds.dart';
import '../../features/master/data/models/product_model.dart';
import 'master_data_remote_ds.dart';

/// One user-facing "module" the Offline Settings screen shows as a
/// checkbox. Each groups 1+ internal sync tasks that share a natural
/// user-facing label (see the plan's registry-grouping rationale — the
/// binding design doc's own moderate granularity, "Customers, Products,
/// Chart of Accounts, Sales Invoices, etc.", not one checkbox per table).
class MasterDataModule {
  final String key;
  final String label;
  final IconData icon;
  final Future<int> Function(AppDatabase db, UserSession session) sync;

  const MasterDataModule({required this.key, required this.label, required this.icon, required this.sync});
}

final Dio _dio = DioClient.instance;

/// Common-master type keys every registered module currently needs offline
/// — a future module extending this list just needs its own type_key added
/// here, no other change.
const List<String> _commonMasterTypeKeys = [
  'UNIT',
  'DEPARTMENT',
  'CONSUMPTION_AREA',
  'PAYMENT_TERMS',
  'PURCHASE_RETURN_REASON',
];

Future<int> _syncProductsAndPricing(AppDatabase db, UserSession session) async {
  final remote = MasterDataRemoteDs();
  var count = 0;

  final productRows = await remote.getAllProducts(clientId: session.clientId, companyId: session.companyId);
  final products = productRows.map(ProductModel.fromJson).toList();
  await ProductsLocalDs(db).upsertProducts(products);
  count += products.length;

  final productIds = products.map((p) => p.id).whereType<String>().toList();
  final uomRows = await remote.getAllProductUoms(productIds);
  await ProductUomLocalDs(db).upsert(uomRows);
  count += uomRows.length;

  final taxGroupsRes = await _dio.get('/rim_tax_groups', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_deleted': 'eq.false',
    'is_active': 'eq.true',
    'select': 'id,group_code,group_name',
    'order': 'group_name.asc',
  });
  final taxGroups = List<Map<String, dynamic>>.from(taxGroupsRes.data as List);
  await GenericLookupLocalDs(db).upsertLookups(
    cacheKey: 'TAX_GROUPS', rows: taxGroups, idOf: (r) => r['id'] as String,
    labelOf: (r) => r['group_name'] as String? ?? '',
    clientId: session.clientId, companyId: session.companyId,
  );
  count += taxGroups.length;

  final memberRows = await remote.getAllTaxGroupMembers(clientId: session.clientId, companyId: session.companyId);
  await TaxGroupMembersLocalDs(db).upsert(memberRows);
  count += memberRows.length;

  final rateRows = await remote.getAllTaxRates(clientId: session.clientId, companyId: session.companyId);
  await TaxRatesLocalDs(db).upsert(rateRows);
  count += rateRows.length;

  final locations = await _postingLocations(session);
  final prices = await remote.getPricingRows(
    clientId: session.clientId, companyId: session.companyId,
    locations: locations.map((r) => r['id'] as String).toList(), prices: true,
  );
  await OfflinePricingLocalDs(db, session).replacePrices(prices);
  count += prices.length;
  return count;
}

Future<int> _syncCustomersSuppliers(AppDatabase db, UserSession session) async {
  // Queries v_rim_accounts_with_parent (migration 134) — see
  // master_cache_providers.dart's accountsProvider for why (self-
  // referencing embeds proved unreliable against this project's live
  // PostgREST regardless of hint form; a view with a plain SQL join
  // sidesteps the problem entirely).
  final res = await _dio.get('/v_rim_accounts_with_parent', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_deleted': 'eq.false',
    'is_active': 'eq.true',
    'or': '(posting_allowed.eq.true,account_nature.eq.Customer,account_nature.eq.Supplier)',
    'select': 'id,account_code,account_name,account_nature,posting_allowed,credit_limit,credit_days,'
        'is_credit_blocked,phone,email,address_line1,address_line2,parent_name,'
        'rim_currencies!account_currency_id(currency_id)',
    'order': 'account_code.asc',
    'limit': '2000',
  });
  final accounts = List<Map<String, dynamic>>.from(res.data as List);
  for (final a in accounts) {
    final currRel = a['rim_currencies'];
    if (currRel is List) a['rim_currencies'] = currRel.isNotEmpty ? currRel.first as Map<String, dynamic>? : null;
    final parentName = a['parent_name'] as String?;
    if (parentName != null) a['parent'] = {'account_name': parentName};
  }
  await AccountsLocalDs(db).upsertAccounts(accounts, clientId: session.clientId, companyId: session.companyId);
  return accounts.length;
}

Future<List<Map<String, dynamic>>> _postingLocations(UserSession session) async {
  final allowed = await _dio.get('/v_user_accessible_locations', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'select': 'id,location_name,location_short',
    'order': 'location_name.asc',
  });
  return List<Map<String, dynamic>>.from(allowed.data as List);
}

Future<int> _syncLocationsAndCurrencies(AppDatabase db, UserSession session) async {
  final lookupDs = GenericLookupLocalDs(db);
  var count = 0;

  final locRes = await _dio.get('/ric_locations', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_active': 'eq.true',
    'is_deleted': 'eq.false',
    'select': 'id,location_name,location_short,is_issue_allowed',
    'order': 'location_name.asc',
  });
  final locations = List<Map<String, dynamic>>.from(locRes.data as List);
  await lookupDs.upsertLookups(
    cacheKey: 'LOCATIONS', rows: locations, idOf: (r) => r['id'] as String,
    labelOf: (r) => r['location_name'] as String? ?? '',
    clientId: session.clientId, companyId: session.companyId,
  );
  count += locations.length;

  // The unfiltered LOCATIONS list also contains transfer destinations.
  // Only the server's current grants may populate the posting picker.
  final accessible = await _postingLocations(session);
  await lookupDs.replaceLookups(
    cacheKey: 'ACCESSIBLE_LOCATIONS_${session.userId}', rows: accessible,
    clientId: session.clientId, companyId: session.companyId,
  );
  count += accessible.length;

  final ccyRes = await _dio.get('/rim_currencies', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_active': 'eq.true',
    'select': 'id,currency_id,currency_name,rate_decimal_places',
    'order': 'currency_id.asc',
  });
  final currencies = List<Map<String, dynamic>>.from(ccyRes.data as List);
  final coRes = await _dio.get('/ric_companies', queryParameters: {
    'id': 'eq.${session.companyId}', 'select': 'id,base_currency,local_currency,cash_sale_currency', 'limit': '1',
  });
  final coList = List<Map<String, dynamic>>.from(coRes.data as List);
  if (coList.isEmpty) {
    throw StateError('Company currencies unavailable. Check access and sync again.');
  }
  final rates = await MasterDataRemoteDs().getPricingRows(
    clientId: session.clientId, companyId: session.companyId,
    locations: accessible.map((r) => r['id'] as String).toList(), prices: false,
  );
  // Do not mix a new base currency with a previous sync's rates.
  await db.transaction(() async {
    await lookupDs.replaceLookups(
      cacheKey: 'CURRENCIES', rows: currencies,
      clientId: session.clientId, companyId: session.companyId,
    );
    await lookupDs.replaceLookups(
      cacheKey: 'COMPANY_CURRENCY_CONFIG', rows: coList,
      clientId: session.clientId, companyId: session.companyId,
    );
    await OfflinePricingLocalDs(db, session).replaceRates(rates);
  });
  count += currencies.length + coList.length + rates.length;
  return count;
}

Future<int> _syncOperationalReferenceData(AppDatabase db, UserSession session) async {
  final lookupDs = GenericLookupLocalDs(db);
  var count = 0;

  for (final typeKey in _commonMasterTypeKeys) {
    final typeRes = await _dio.get('/rim_common_master_types', queryParameters: {
      'type_key': 'eq.$typeKey', 'select': 'id', 'limit': '1',
    });
    final typeList = typeRes.data as List;
    if (typeList.isEmpty) continue;
    final typeId = (typeList.first as Map<String, dynamic>)['id'] as String;
    final res = await _dio.get('/rim_common_masters', queryParameters: {
      'type_id': 'eq.$typeId',
      'client_id': 'eq.${session.clientId}',
      'company_id': 'eq.${session.companyId}',
      'is_deleted': 'eq.false',
      'is_active': 'eq.true',
      'select': 'id,description',
      'order': 'sort_order.asc,description.asc',
    });
    final rows = List<Map<String, dynamic>>.from(res.data as List);
    await lookupDs.upsertLookups(
      cacheKey: 'COMMON_MASTERS_$typeKey', rows: rows, idOf: (r) => r['id'] as String,
      labelOf: (r) => r['description'] as String? ?? '',
      clientId: session.clientId, companyId: session.companyId,
    );
    count += rows.length;
  }

  // Department -> Consumption Area (rim_department_consumption_areas) —
  // a relational join, not a flat common-master list (consumption_area_id
  // is company-wide UNIQUE, belongs to exactly ONE department per
  // 066_material_consumption.sql), so it fits GenericLookupCache's
  // existing parentId column exactly (same "city -> division -> country
  // chain" mechanism countriesProvider/citiesProvider already use) —
  // cached under id=consumption_area_id, parentId=department_id, read back
  // offline via getLookups(parentId: departmentId).
  final deptAreasRes = await _dio.get('/rim_department_consumption_areas', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_deleted': 'eq.false',
    'select': 'department_id,consumption_area_id,area:rim_common_masters!consumption_area_id(id,description)',
  });
  final deptAreaRows = (deptAreasRes.data as List).map((e) {
    final m = e as Map<String, dynamic>;
    final area = m['area'] as Map<String, dynamic>?;
    return {'department_id': m['department_id'], 'id': area?['id'], 'description': area?['description']};
  }).where((r) => r['id'] != null).toList();
  await lookupDs.upsertLookups(
    cacheKey: 'DEPARTMENT_CONSUMPTION_AREAS', rows: deptAreaRows, idOf: (r) => r['id'] as String,
    labelOf: (r) => r['description'] as String? ?? '',
    parentIdOf: (r) => r['department_id'] as String? ?? '',
    clientId: session.clientId, companyId: session.companyId,
  );
  count += deptAreaRows.length;

  final chargesRes = await _dio.get('/rim_additional_charges', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_deleted': 'eq.false',
    'is_active': 'eq.true',
    'select': '*',
    'order': 'sort_order.asc,charge_name.asc',
  });
  final charges = List<Map<String, dynamic>>.from(chargesRes.data as List);
  await lookupDs.upsertLookups(
    cacheKey: 'ADDITIONAL_CHARGES', rows: charges, idOf: (r) => r['id'] as String,
    labelOf: (r) => r['charge_name'] as String? ?? '',
    clientId: session.clientId, companyId: session.companyId,
  );
  count += charges.length;

  final usersRes = await _dio.get('/rim_users', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_active': 'eq.true',
    'is_deleted': 'eq.false',
    'select': 'id,full_name',
    'order': 'full_name.asc',
  });
  final users = List<Map<String, dynamic>>.from(usersRes.data as List);
  await lookupDs.upsertLookups(
    cacheKey: 'USERS', rows: users, idOf: (r) => r['id'] as String,
    labelOf: (r) => r['full_name'] as String? ?? '',
    clientId: session.clientId, companyId: session.companyId,
  );
  count += users.length;

  // Sales Executives (migration 103) — decoupled from rim_users, feeds the
  // "Sales Person" picker on Quotation/Order/Invoice. USERS above stays
  // reserved for signature (prepared_by/authorised_by) resolution only.
  final salesExecsRes = await _dio.get('/rim_sales_executives', queryParameters: {
    'client_id': 'eq.${session.clientId}',
    'company_id': 'eq.${session.companyId}',
    'is_active': 'eq.true',
    'is_deleted': 'eq.false',
    'select': 'id,employee_code,full_name',
    'order': 'full_name.asc',
  });
  final salesExecs = List<Map<String, dynamic>>.from(salesExecsRes.data as List);
  await lookupDs.upsertLookups(
    cacheKey: 'SALES_EXECUTIVES', rows: salesExecs, idOf: (r) => r['id'] as String,
    labelOf: (r) => r['full_name'] as String? ?? '',
    clientId: session.clientId, companyId: session.companyId,
  );
  count += salesExecs.length;

  final modesRes = await _dio.get('/rim_payment_modes', queryParameters: {
    'is_active': 'eq.true', 'is_deleted': 'eq.false',
    'select': 'payment_mode_code,payment_mode_name',
    'or': '(is_system.eq.true,and(client_id.eq.${session.clientId},company_id.eq.${session.companyId}))',
    'order': 'payment_mode_name.asc',
  });
  final modes = List<Map<String, dynamic>>.from(modesRes.data as List);
  await lookupDs.upsertLookups(
    cacheKey: 'PAYMENT_MODES', rows: modes, idOf: (r) => r['payment_mode_code'] as String,
    labelOf: (r) => r['payment_mode_name'] as String? ?? '',
    clientId: session.clientId, companyId: session.companyId,
  );
  count += modes.length;

  return count;
}

Future<int> _syncSalesInvoiceSetup(AppDatabase db, UserSession session) async {
  final lookupDs = GenericLookupLocalDs(db);
  var count = 0;

  final setupRes = await _dio.get('/ric_user_quick_invoice_setup', queryParameters: {
    'client_id': 'eq.${session.clientId}', 'company_id': 'eq.${session.companyId}',
    'user_id': 'eq.${session.userId}', 'is_deleted': 'eq.false', 'is_active': 'eq.true',
    'select': '*,'
        'location:ric_locations!location_id(location_name),'
        'cash_customer:rim_accounts!cash_customer_id(account_code,account_name),'
        'default_sales_person:rim_sales_executives!default_sales_person_id(full_name)',
    'limit': '1',
  });
  final setupList = List<Map<String, dynamic>>.from(setupRes.data as List);
  await lookupDs.replaceUserLookup(
    cacheKey: 'QUICK_INVOICE_SETUP', row: setupList.firstOrNull, userId: session.userId,
    clientId: session.clientId, companyId: session.companyId,
  );
  count += setupList.length;

  final controlsRes = await _dio.get('/ric_user_sales_controls', queryParameters: {
    'client_id': 'eq.${session.clientId}', 'company_id': 'eq.${session.companyId}',
    'user_id': 'eq.${session.userId}', 'is_deleted': 'eq.false',
    'select': 'can_override_price,can_give_discount,max_discount_percent,can_view_cost_price',
    'limit': '1',
  });
  final controlsList = List<Map<String, dynamic>>.from(controlsRes.data as List);
  await lookupDs.replaceUserLookup(
    cacheKey: 'USER_SALES_CONTROLS', row: controlsList.firstOrNull, userId: session.userId,
    clientId: session.clientId, companyId: session.companyId,
  );
  count += controlsList.length;

  return count;
}

/// Snapshots `v_batch_stock_balance`/`v_serial_stock_status` for THIS
/// user's own location — the piece that lets a batch/serial-tracked
/// product be sold/held while offline at the POS till (previously hard-
/// blocked, see pos_new_sale_screen.dart's `_charge()`/`_hold()`). Fetched
/// in bulk (no product_id filter — both views already only return rows
/// with real remaining stock) rather than per-product, since a till-side
/// sync has no practical way to know in advance which of its products a
/// cashier might scan next.
Future<int> _syncPosBatchSerialBalances(AppDatabase db, UserSession session) async {
  final locationId = session.locationId;
  if (locationId == null || locationId.isEmpty) return 0;
  final ds = PosBatchSerialLocalDs(db);

  final batchRes = await _dio.get('/v_batch_stock_balance', queryParameters: {
    'client_id': 'eq.${session.clientId}', 'company_id': 'eq.${session.companyId}',
    'location_id': 'eq.$locationId', 'balance': 'gt.0',
  });
  final batchRows = List<Map<String, dynamic>>.from(batchRes.data as List)
      .map((r) => {...r, 'client_id': session.clientId, 'company_id': session.companyId, 'location_id': locationId})
      .toList();

  final serialRes = await _dio.get('/v_serial_stock_status', queryParameters: {
    'client_id': 'eq.${session.clientId}', 'company_id': 'eq.${session.companyId}',
    'location_id': 'eq.$locationId', 'status': 'eq.IN_STOCK',
  });
  final serialRows = List<Map<String, dynamic>>.from(serialRes.data as List)
      .map((r) => {...r, 'client_id': session.clientId, 'company_id': session.companyId, 'location_id': locationId})
      .toList();

  await ds.replaceForLocation(
    clientId: session.clientId, companyId: session.companyId, locationId: locationId,
    batchRows: batchRows, serialRows: serialRows,
  );
  return batchRows.length + serialRows.length;
}

final List<MasterDataModule> masterDataModules = [
  const MasterDataModule(key: 'PRODUCTS_PRICING', label: 'Products & Pricing', icon: Icons.inventory_2_outlined, sync: _syncProductsAndPricing),
  const MasterDataModule(key: 'CUSTOMERS_SUPPLIERS', label: 'Customers & Suppliers', icon: Icons.people_outline, sync: _syncCustomersSuppliers),
  const MasterDataModule(key: 'LOCATIONS_CURRENCIES', label: 'Locations & Currencies', icon: Icons.place_outlined, sync: _syncLocationsAndCurrencies),
  const MasterDataModule(key: 'OPERATIONAL_REFERENCE_DATA', label: 'Operational Reference Data', icon: Icons.tune, sync: _syncOperationalReferenceData),
  const MasterDataModule(key: 'SALES_INVOICE_SETUP', label: 'Sales Invoice Setup', icon: Icons.point_of_sale_outlined, sync: _syncSalesInvoiceSetup),
  const MasterDataModule(key: 'POS_BATCH_SERIAL_STOCK', label: 'POS Batch/Serial Stock', icon: Icons.qr_code_2_outlined, sync: _syncPosBatchSerialBalances),
];
