import 'package:dio/dio.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/features/purchase/data/models/grn_model.dart';
import 'package:sakal/features/purchase/domain/repositories/grn_repository.dart';
import 'package:sakal/features/purchase/presentation/providers/grn_providers.dart';
import 'package:sakal/features/purchase/presentation/screens/grn_list_screen.dart';
import 'package:sakal/features/sales/data/models/sales_invoice_header.dart';
import 'package:sakal/features/sales/domain/repositories/sales_invoice_repository.dart';
import 'package:sakal/features/sales/presentation/providers/sales_invoice_providers.dart';
import 'package:sakal/features/sales/presentation/screens/sales_invoice_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sakal/core/layout/app_shell.dart';
import 'package:sakal/core/layout/group_landing_screen.dart';
import 'package:sakal/core/layout/mobile_directory.dart';
import 'package:sakal/core/layout/module_landing_screen.dart';
import 'package:sakal/core/layout/sidebar.dart';
import 'package:sakal/core/layout/screen_header.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/network/dio_client.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/theme/app_theme.dart';
import 'package:sakal/core/theme/theme_presets.dart';
import 'package:sakal/core/utils/responsive.dart';
import 'package:sakal/features/dashboard/presentation/screens/dashboard_screen.dart';

class _Invoices extends Mock implements SalesInvoiceRepository {}
class _Receipts extends Mock implements GrnRepository {}

const _company = UserSession(userId:'demo', clientId:'demo', clientNo:'sample', companyId:'one',
  companyName:'Hardware Business',fullName:'Rahul',username:'sample');

MenuFeature _task(String label,String route,{bool star=false}) => MenuFeature.fromJson({
  'feature_code':route,'feature_name':label,'screen_name':route,'is_favorite':star,
});
MenuGroup _group(String code,String name,List<MenuFeature> tasks) =>
  MenuGroup(groupCode:code,groupName:name,serialNo:1,features:tasks);

List<MenuModule> _menu({bool star=false})=>[
  MenuModule(moduleCode:'SL',moduleName:'Sales',serialNo:1,groups:[
    _group('SL-T','Transactions',[
      _task('Sales Quotation', RouteNames.salesQuotations),
      _task('Sales Order', RouteNames.salesOrders),
      _task('Sales Invoice', RouteNames.salesInvoices,star:star),
      _task('Pending Approvals', RouteNames.salesPendingApprovals),
      _task('Sales Return', RouteNames.salesReturns),
      _task('Sales Delivery', RouteNames.salesDeliveries),
      _task('Cash Receipt', RouteNames.salesReceipts),
      _task('Credit Sales Invoice',RouteNames.creditSalesInvoices),
    ]),
    _group('SL-R','Reports',[
      _task('Sales Register','/demo/register'),
      _task('Item-wise Gross Profit','/demo/report/items'),
      _task('Customer-wise Gross Profit','/demo/report/customers'),
    ]),
  ]),
  for(final pair in [('PR','Purchase'),('IN','Inventory'),('FN','Finance'),('AD','Settings'),('POS','Point of Sale')])
    MenuModule(moduleCode:pair.$1,moduleName:pair.$2,serialNo:2,groups:[
      _group(pair.$1,'Tools',[_task('${pair.$2} example','/demo/${pair.$1}')]),
    ]),
];

Future<void> _open(WidgetTester t, {Size size=const Size(390,844), List<MenuModule>? menu, double scale=1,
    bool realLists=false, List<Override> overrides=const [], bool pending=false, bool fail=false, UserSession session=_company}) async {
  t.view.devicePixelRatio=1;
  t.view.physicalSize=size;
  addTearDown(t.view.reset);
  final dio=DioClient.instance;
  final intercept=InterceptorsWrapper(onRequest:(request,handler) {
    dynamic data=[];
    if(request.path.contains('fn_dashboard_pending_actions')) {
      if(fail) {
        handler.reject(DioException(requestOptions: request));
        return;
      }
      if(pending) data=[{'document_type':'Sales invoice','pending_count':3,'route':RouteNames.salesInvoices}];
    }
    if(pending && request.path.contains('ric_user_notifications')){
      data=[{'id':'1','notification_type':'demo','title':'Sales register ready',
        'created_at':DateTime.now().subtract(const Duration(minutes:4)).toIso8601String()}];
    }
    handler.resolve(Response(requestOptions:request,data:data,statusCode:200));
  });
  dio.interceptors.insert(0, intercept);
  addTearDown(()=>dio.interceptors.remove(intercept));
  final router=GoRouter(initialLocation:RouteNames.dashboard,routes:[
    ShellRoute(builder:(_,state,child)=>TouchLayoutScope(enabled:true,child:AppShell(directory:!realLists || [RouteNames.dashboard,RouteNames.module,RouteNames.group].contains(state.topRoute?.path),child:child)),routes:[
      GoRoute(path:RouteNames.dashboard,builder:(_,__)=>const DashboardScreen()),
      GoRoute(path:RouteNames.module,builder:(_,s)=>ModuleLandingScreen(moduleCode:s.pathParameters['moduleCode']!)),
      GoRoute(path:RouteNames.group,builder:(_,s)=>GroupLandingScreen(groupCode:s.pathParameters['groupCode']!)),
      if (realLists) ...[
        GoRoute(path:RouteNames.salesInvoices,builder:(_,__)=>const SalesInvoiceListScreen()),
        GoRoute(path:RouteNames.goodsReceipt,builder:(_,__)=>const GrnListScreen()),
        for(final entry in [RouteNames.salesInvoiceEntry,RouteNames.grnEntry])
          GoRoute(path:entry,builder:(_,s) {
            final data=s.extra! as Map;
            final key=entry==RouteNames.salesInvoiceEntry ? 'invoice':'grn';
            return Text("${data['${key}No']} · ${data['${key}Date']}");
          }),
      ],
    ]),
    if (!realLists) GoRoute(path:RouteNames.salesInvoices,builder:(_,__)=>const Scaffold(body:Text('Invoice list destination'))),
  ]);
  addTearDown(router.dispose);
  await t.pumpWidget(ProviderScope(overrides:[
    sessionProvider.overrideWith((_)=>session),
    menuProvider.overrideWith((_)=>menu??_menu()),
    syncEngineProvider.overrideWithValue(SyncEngine(null)),
    ...overrides,
  ],child:RepaintBoundary(key:const Key('capture'),child:MaterialApp.router(
    theme:AppTheme.forPreset(ThemePresetConfig.all[ThemePreset.navy]!),
    debugShowCheckedModeBanner:false,routerConfig:router,
    builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scale)),
      child:child!),
  ))));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t,Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main(){
  for (final purchase in [false, true]) {
    final moduleName = purchase ? 'Purchase' : 'Sales';
    testWidgets('$moduleName opens only authorized tasks, preserves search and returns from a draft', (t) async {
      // This harness has real route transitions. Match the production delay so
      // header cleanup happens after the leaving page is disposed.
      final delay = screenHeaderClearDelay;
      screenHeaderClearDelay = const Duration(milliseconds:400);
      addTearDown(() => screenHeaderClearDelay = delay);
      final sales = _Invoices();
      final receipts = _Receipts();
      when(() => sales.listInvoices(clientId:any(named:'clientId'), companyId:any(named:'companyId'),
        status:any(named:'status'),saleType:any(named:'saleType'),search:any(named:'search'),
        limit:any(named:'limit'),offset:any(named:'offset'))).thenAnswer((call) async => [
          SalesInvoiceHeader.fromJson(const {
            'invoice_no':'SI-001','invoice_date':'2026-07-01','status':'DRAFT',
            'sale_type':'CASH','customer':{'account_name':'Cash sale'},'currency':{'currency_id':'USD'},
            'grand_total': 25,
          }),
        ]);
      when(() => receipts.listGrns(clientId:any(named:'clientId'), companyId:any(named:'companyId'),
        status:any(named:'status'),search:any(named:'search'),limit:any(named:'limit'),offset:any(named:'offset')))
        .thenAnswer((call) async => [
          if (call.namedArguments[#status] != 'APPROVED') GrnModel.fromJson(const {
            'id':'001','client_id':'demo','company_id':'one','location_id':'loc-001',
            'grn_no':'GRN-001','grn_date':'2026-07-01','status':'DRAFT','supplier_id':'S-01',
            'supplier':{'account_code':'V-101','account_name':'Hardware Supply Shop'},
            'receipt_mode':'AGAINST_PO','currency':{'currency_id':'USD'},'grand_total':234.50,
          }),
        ]);
      final title = purchase ? 'Goods Receipt' : 'Sales Invoice';
      final task = _task(title,purchase ? RouteNames.goodsReceipt : RouteNames.salesInvoices);
      final module = MenuModule(moduleCode:purchase ? 'PR' : 'SL',moduleName:moduleName,serialNo:1,
        groups:[_group('T','Transactions',[task])]);
      await _open(t,menu:[module],realLists:true, overrides:[
        salesInvoiceRepositoryProvider.overrideWithValue(sales),
        grnRepositoryProvider.overrideWithValue(receipts),
      ]);
      await _tap(t,find.text(moduleName));
      expect(find.text('Reports'),findsNothing);
      await t.enterText(find.byType(TextField), 'e');
      await t.pumpAndSettle();
      await _tap(t,find.text(title));
      final search = find.byKey(Key(purchase ? 'grn_search' : 'invoice_search'));
      expect(search,findsOneWidget);
      expect(find.byKey(Key(purchase ? 'new_grn':'new_invoice')),findsNothing);
      if (purchase) {
        await _tap(t,find.text('Approved'));
        expect(find.text('No matching receipts'),findsOneWidget);
        await _tap(t,find.text('Draft'));
      }
      await t.enterText(search, purchase ? 'v-101' : 'SI-0');
      await t.pumpAndSettle();
      final card = find.text(purchase ? 'Hardware Supply Shop' : 'Cash sale');
      await _tap(t,card);
      expect(find.text(purchase ? 'GRN-001 · 2026-07-01':'SI-001 · 2026-07-01'),findsOneWidget);
      await _tap(t,find.byTooltip('Back'));
      expect(card,findsOneWidget);
      await _tap(t,find.byTooltip('Back'));
      await t.pump(const Duration(milliseconds:500));
      await t.pumpAndSettle();
      expect(find.byType(MobileDirectory),findsOneWidget);
      expect(t.widget<TextField>(find.byType(TextField)).controller?.text,'e');
      await _tap(t,find.byTooltip('Back'));
      expect(find.byType(DashboardScreen),findsOneWidget);
      expect(t.takeException(),isNull);
    });
  }

  testWidgets('Home uses the current user menu. Sales filters and search open the configured route', (t) async {
    await _open(t,menu:[_menu().first]);
    expect(find.text('Purchase'),findsNothing);
    expect(find.text('Hardware Business'),findsOneWidget);
    await _tap(t,find.text('Sales'));
    expect(find.byType(MobileDirectory),findsOneWidget);
    await _tap(t,find.widgetWithText(ChoiceChip,'Reports'));
    expect(find.text('Sales Register'),findsOneWidget);
    expect(find.text('Cash Receipt'),findsNothing);
    await _tap(t,find.widgetWithText(ChoiceChip,'All'));
    await t.enterText(find.byType(TextField),'invoice');
    await t.pumpAndSettle();
    expect(find.text('Sales Order'),findsNothing);
    await _tap(t,find.text('Sales Invoice'));
    expect(find.text('Invoice list destination'),findsOneWidget);
  });

  testWidgets('global search and favorites respect access and menu changes', (t) async {
    await _open(t,menu:[_menu().first]);
    await _tap(t,find.text('Search'));
    await t.enterText(find.byType(TextField),'Finance');
    await t.pumpAndSettle();
    expect(find.text('No matching screens.'),findsOneWidget);
    await t.enterText(find.byType(TextField),'Cash Receipt');
    await t.pumpAndSettle();
    await _tap(t,find.byTooltip('Add to favorites'));
    await _tap(t,find.byTooltip('Close'));
    await _tap(t,find.descendant(of:find.byType(MobileDirectoryBar),matching:find.text('Favorites')));
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of:sheet,matching:find.text('Cash Receipt')),findsOneWidget);
    await _tap(t,find.descendant(of:sheet,matching:find.byTooltip('Remove from favorites')));
    expect(find.textContaining('Tap the star'),findsOneWidget);
  });

  testWidgets('navigation drawer preserves module and group access', (t) async {
    await _open(t);
    await _tap(t,find.text('Menu'));
    await _tap(t,find.descendant(of:find.byType(MobileMenuDrawer),matching:find.text('Sales')));
    await _tap(t,find.text('Transactions'));
    expect(find.text('Sales Order'),findsOneWidget);
    await _tap(t,find.byTooltip('Back'));
    expect(find.text('Sales'),findsOneWidget);
    await _tap(t,find.text('Home'));
    expect(find.text('Quick access'),findsOneWidget);
  });

  testWidgets('real pending counts and activity are navigable', (t) async {
    await _open(t,pending:true);
    expect(find.text('3'),findsOneWidget);
    expect(find.text('Sales register ready'),findsOneWidget);
    await _tap(t,find.text('Sales invoice'));
    expect(find.text('Invoice list destination'),findsOneWidget);
  });

  testWidgets('failed request is distinct from an empty result', (t) async {
    await _open(t,menu:[],fail:true);
    expect(find.text('No modules available.'),findsOneWidget);
    expect(find.byTooltip('Retry'),findsOneWidget);
    expect(find.text('You’re all caught up'),findsNothing);
  });

  testWidgets('short landscape, keyboard and tablet keep touch navigation', (t) async {
    await _open(t,size:const Size(844,390));
    await _tap(t,find.text('Search'));
    t.view.viewInsets=const FakeViewPadding(bottom:210);
    await t.pumpAndSettle();
    expect(t.takeException(),isNull);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await _tap(t,find.byTooltip('Close'));
    t.view.physicalSize=const Size(1280,800);
    await t.pumpAndSettle();
    expect(find.byType(MobileDirectoryBar),findsOneWidget);
    expect(t.takeException(),isNull);
  },variant:TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('narrow phone supports large text and account menu', (t) async {
    await _open(t,size:const Size(320,640), scale:1.4);
    await _tap(t,find.byTooltip('Account'));
    expect(find.text('Sign Out'),findsOneWidget);
    expect(t.takeException(),isNull);
  });

  testWidgets('wide desktop still uses its sidebar and original module cards', (t) async {
    await _open(t,size:const Size(1366,860));
    expect(find.byType(Sidebar),findsOneWidget);
    expect(find.byType(MobileDirectoryBar),findsNothing);
    expect(find.text('Quick Access'),findsOneWidget);
    await _tap(t,find.text('Sales').last);
    expect(find.text('11 function(s) available'),findsOneWidget);
  },variant:TargetPlatformVariant.only(TargetPlatform.windows));
}
