import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/services/local_storage.dart';
import 'package:sakal/core/theme/app_theme.dart';
import 'package:sakal/core/theme/mobile_ui.dart';
import 'package:sakal/core/theme/theme_presets.dart';
import 'package:sakal/core/utils/responsive.dart';
import 'package:sakal/features/auth/presentation/screens/landing_screen.dart';
import 'package:sakal/features/auth/presentation/screens/login_screen.dart';
import 'package:sakal/features/auth/presentation/screens/phone_auth.dart';
import 'package:sakal/features/auth/presentation/screens/register_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Finder _control(String id) => find.byKey(Key(id));

Future<void> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  bool welcome = false,
  bool saved = false,
  bool cache = false,
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.reset();
  });
  SharedPreferences.setMockInitialValues({if (saved) 'client_no': 'DEMO-01'});
  FlutterSecureStorage.setMockInitialValues({if (cache) 'off_username': 'demo'});
  await LocalStorage.init();
  final router = GoRouter(
    initialLocation: welcome ? RouteNames.landing : RouteNames.login,
    routes: [
      GoRoute(
          path: RouteNames.landing,
          builder: (_, __) => const TouchLayoutScope(enabled: true, child: LandingScreen())),
      GoRoute(
          path: RouteNames.login,
          builder: (_, __) => const TouchLayoutScope(enabled: true, child: LoginScreen())),
      GoRoute(
          path: RouteNames.register,
          builder: (_, __) => const TouchLayoutScope(enabled: true, child: RegisterScreen())),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
      child: MaterialApp.router(
    theme: AppTheme.forPreset(ThemePresetConfig.all[ThemePreset.navy]!),
    debugShowCheckedModeBanner: false,
    routerConfig: router,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
  )));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('welcome routes to sign in and registration help opens registration', (tester) async {
    await _open(tester, welcome: true);
    expect(find.byType(PhoneWelcome), findsOneWidget);
    expect(find.textContaining('Rigvedam Innovations'), findsOneWidget);
    await _tap(tester, find.text('Sign in'));
    expect(find.byType(PhoneSignIn), findsOneWidget);
    expect(find.textContaining('Rigvedam Innovations'), findsOneWidget);
    expect(_control('login_email'), findsOneWidget);
    expect(_control('login_client_no'), findsNothing);
    expect(find.text('Work offline'), findsNothing);
    await _tap(tester, find.byTooltip('What is registration?'));
    expect(find.text('Registering your business'), findsOneWidget);
    await _tap(tester, find.text('Register Now'));
    expect(find.byType(PhoneRegistration), findsOneWidget);
  });

  testWidgets('register on first launch works in a short landscape window', (tester) async {
    await _open(tester, welcome: true, size: const Size(740, 320));
    await _tap(tester, find.text('Register your business'));
    expect(find.byType(PhoneRegistration), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('validates required fields locally before either sign-in method', (tester) async {
    await _open(tester);
    await _tap(tester, _control('btn_login'));
    expect(find.text('Email is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
    await _tap(tester, _control('method_client'));
    await _tap(tester, _control('btn_login'));
    expect(find.text('Client ID is required'), findsOneWidget);
    expect(find.text('Username is required'), findsOneWidget);
    expect(find.text('Email is required'), findsNothing);
  });

  testWidgets('email, client fields and password survive switching modes and rotating', (tester) async {
    await _open(tester);
    await tester.enterText(_control('login_email'), 'demo@example.invalid');
    await tester.enterText(_control('login_password'), 'sample');
    expect(tester.widget<EditableText>(find.byType(EditableText).last).obscureText, isTrue);
    await _tap(tester, find.byTooltip('Show password'));
    expect(tester.widget<EditableText>(find.byType(EditableText).last).obscureText, isFalse);
    await _tap(tester, find.byTooltip('Hide password'));
    await _tap(tester, _control('method_client'));
    await tester.enterText(_control('login_client_no'), 'DEMO-01');
    await tester.enterText(_control('login_username'), 'demo');
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(find.byType(PhoneSignIn), findsOneWidget);
    expect(find.text('demo'), findsOneWidget);
    expect(find.text('DEMO-01'), findsOneWidget);
    await _tap(tester, _control('method_email'));
    expect(find.text('demo@example.invalid'), findsOneWidget);
    expect(tester.widget<EditableText>(find.byType(EditableText).last).controller.text, 'sample');
    expect(tester.widget<EditableText>(find.byType(EditableText).last).obscureText, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('landscape keeps the full submit action visible for both methods', (tester) async {
    await _open(tester, size: const Size(740, 320));
    for (final id in ['method_email', 'method_client']) {
      await _tap(tester, _control(id));
      final bounds = tester.getRect(_control('btn_login'));
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.bottom, lessThanOrEqualTo(320));
      expect(_control('btn_login').hitTestable(), findsOneWidget);
    }
  });

  testWidgets('cache and saved client are both needed for the native offline choice', (tester) async {
    await _open(tester, saved: true);
    expect(find.text('Work offline'), findsNothing);
    await _tap(tester, _control('method_client'));
    expect(_control('login_client_no'), findsNothing);
    expect(find.text('Client: DEMO-01'), findsOneWidget);
  });

  testWidgets('a cached username alone does not enable offline sign-in', (tester) async {
    await _open(tester, cache: true);
    expect(find.text('Work offline'), findsNothing);
  });

  testWidgets('eligible offline sign-in shows the saved client and username only', (tester) async {
    await _open(tester, saved: true, cache: true);
    await _tap(tester, find.text('Work offline'));
    expect(find.text('Client: DEMO-01'), findsOneWidget);
    expect(_control('login_username'), findsOneWidget);
    expect(_control('login_email'), findsNothing);
    expect(_control('method_email'), findsNothing);
    expect(find.text('Sign in offline'), findsOneWidget);
    await _tap(tester, find.text('Work offline'));
    expect(_control('method_email'), findsOneWidget);
    expect(_control('login_username'), findsOneWidget);
  }, skip: kIsWeb);

  testWidgets('320 width, 140 percent text and keyboard leave form scrollable', (tester) async {
    await _open(tester, size: const Size(320, 640), scale: 1.4);
    await _tap(tester, _control('method_client'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await _tap(tester, _control('btn_login'));
    expect(find.text('Username is required'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, find.text('Register'));
    expect(find.byType(PhoneRegistration), findsOneWidget);
  });

  testWidgets('large Android tablet keeps the touch login', (tester) async {
    await _open(tester, size: const Size(1200, 840));
    expect(find.byType(PhoneSignIn), findsOneWidget);
    expect(tester.getSize(_control('btn_login')).width, lessThan(500));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('desktop keeps the original form and alternate login link', (tester) async {
    await _open(tester, size: const Size(1280, 800));
    expect(find.byType(PhoneSignIn), findsNothing);
    expect(find.text('Enter your credentials to continue'), findsOneWidget);
    expect(find.textContaining('Rigvedam Innovations'), findsOneWidget);
    await _tap(tester, find.text('Sign in with Client ID instead'));
    expect(_control('login_username'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('mobile help is branded and dismissing keeps sign-in inputs', (tester) async {
    await _open(tester, size: const Size(320, 568), scale: 1.4);
    await tester.enterText(_control('login_email'), 'sample@example.invalid');
    await _tap(tester, find.byTooltip('What is registration?'));
    expect(find.byType(PhoneAuthDialog), findsOneWidget);
    expect(Theme.of(tester.element(find.text('Register Now'))).colorScheme.primary, MobileUi.green);
    await _tap(tester, find.byTooltip('Close'));
    expect(find.text('sample@example.invalid'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop registration help and form keep the desktop preset', (tester) async {
    await _open(tester, size: const Size(1280, 800));
    await _tap(tester, find.byIcon(Icons.help_outline).first);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(PhoneAuthDialog), findsNothing);
    await _tap(tester, find.text('Register Now'));
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.byType(PhoneRegistration), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('register, change country, review accounting and open help without submitting', (tester) async {
    await _open(tester);
    await _tap(tester, find.text('Register'));
    final fields = find.byType(TextFormField);
    Future<void> fill(int i, String value) => tester.enterText(fields.at(i), value);
    Future<void> next() => _tap(tester, find.text('Continue'));
    await next();
    expect(find.text('Email is required'), findsOneWidget);
    await fill(0, 'Sample business');
    await fill(1, 'Sample contact');
    await fill(2, 'sample@example.invalid');
    await _tap(tester, find.text('India').first);
    await _tap(tester, find.text('Zambia').last);
    expect(find.text('+260'), findsOneWidget);
    await next();
    expect(find.text('Step 2 of 5'), findsOneWidget);
    await _tap(tester, find.byTooltip('About Company Name'));
    expect(find.byType(PhoneAuthDialog), findsOneWidget);
    await _tap(tester, find.text('Got it'));
    await fill(0, 'Example company');
    await fill(1, 'EXAMPLE');
    await _tap(tester, find.text('CDF').last);
    await _tap(tester, find.text('ZMW').last);
    await next();
    expect(find.text('Step 3 of 5'), findsOneWidget);
    await fill(0, 'Sample location');
    await fill(1, 'SHOP');
    await next();
    expect(find.text('Step 4 of 5'), findsOneWidget);
    String selected() => tester.widgetList<PhoneAccountingOption>(find.byType(PhoneAccountingOption))
        .singleWhere((option) => option.selected).value;
    expect(selected(), 'ZAMBIA');
    await _tap(tester, find.text('OHADA / SYSCOHADA'));
    await next();
    expect(find.text('Step 5 of 5'), findsOneWidget);
    await _tap(tester, find.byTooltip('About Email Address'));
    await _tap(tester, find.text('Got it'));
    await _tap(tester, find.byTooltip('Show password'));
    expect(find.byTooltip('Hide password'), findsOneWidget);
    await _tap(tester, find.byTooltip('Back'));
    expect(selected(), 'OHADA');
    expect(tester.takeException(), isNull);
  });

  testWidgets('short landscape sync, long errors and registration completion scroll', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(740, 320);
    addTearDown(tester.view.reset);
    for (final errors in <List<String>?>[null, [], List.filled(12, 'Sample document')]) {
      await tester.pumpWidget(MaterialApp(home: PhoneSyncStatus(
          done: 1, total: 2, errors: errors, onContinue: () {})));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    await _tap(tester, find.text('Continue to Dashboard'));
    var copied = false;
    await tester.pumpWidget(MaterialApp(home: PhoneRegistrationDone(
        clientNo: 'SAMPLE-01', onCopy: () => copied = true, onLogin: () {})));
    await _tap(tester, find.text('Copy to Clipboard'));
    expect(copied, isTrue);
    await _tap(tester, find.text('Go to Sign In'));
    expect(tester.takeException(), isNull);
  });
}
