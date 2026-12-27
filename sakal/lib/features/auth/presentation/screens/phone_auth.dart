import 'package:flutter/material.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/mobile_ui.dart';

part 'phone_registration.dart';

abstract final class _AuthStyle {
  static const width = 440.0;
  static const wideForm = 744.0;
  static const minSplitWidth = 640.0;
  static const compactPadding = EdgeInsets.symmetric(horizontal: MobileUi.edge, vertical: MobileUi.md);
  static const actionHeight = 56.0;
  static const compactHeight = 520.0;
  static const fieldBorder = Color(0xffafc7bf);
  static const splash = Color(0xff0d6253);
  static const offlineInk = Color(0xff80520b);
  static const offlineBg = Color(0xfffff2d6);
  static const backdrop = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [splash, MobileUi.pine, MobileUi.ink],
    ),
  );
  static const shape = RoundedRectangleBorder(borderRadius: MobileUi.fieldCorners);
  static const outline = OutlineInputBorder(
    borderRadius: MobileUi.fieldCorners,
    borderSide: BorderSide(color: fieldBorder),
  );
  static const padding = EdgeInsets.symmetric(horizontal: MobileUi.edge, vertical: MobileUi.xl);

  static ThemeData theme(ThemeData theme) {
    final colors = theme.colorScheme.copyWith(
      primary: MobileUi.green,
      onPrimary: Colors.white,
      secondary: MobileUi.green,
      onSurface: MobileUi.ink,
      onSurfaceVariant: MobileUi.muted,
      error: MobileUi.warning,
    );
    return theme.copyWith(
      colorScheme: colors,
      textTheme: theme.textTheme.apply(bodyColor: MobileUi.ink, displayColor: MobileUi.ink),
      tooltipTheme: TooltipThemeData(
        decoration: const BoxDecoration(color: MobileUi.pine, borderRadius: MobileUi.fieldCorners),
        textStyle: theme.textTheme.bodyMedium?.copyWith(color: Colors.white, height: 1.4),
        padding: const EdgeInsets.all(MobileUi.md),
        margin: const EdgeInsets.symmetric(horizontal: MobileUi.edge),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: MobileUi.green,
          foregroundColor: Colors.white,
          disabledBackgroundColor: MobileUi.pine,
          minimumSize: const Size(0, actionHeight),
          shape: shape,
          textStyle: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: MobileUi.green,
        selectionColor: MobileUi.mint,
        selectionHandleColor: MobileUi.green,
      ),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        fillColor: Colors.white,
        labelStyle: const TextStyle(color: MobileUi.muted),
        floatingLabelStyle: const TextStyle(color: MobileUi.green),
        prefixIconColor: MobileUi.muted,
        suffixIconColor: MobileUi.muted,
        border: outline,
        enabledBorder: outline,
        errorMaxLines: 3,
        errorStyle: theme.textTheme.bodySmall?.copyWith(color: MobileUi.warning),
        focusedBorder: outline.copyWith(borderSide: const BorderSide(color: MobileUi.green, width: 2)),
        errorBorder: outline.copyWith(borderSide: const BorderSide(color: MobileUi.warning)),
        focusedErrorBorder: outline.copyWith(borderSide: const BorderSide(color: MobileUi.warning, width: 2)),
        contentPadding: const EdgeInsets.all(MobileUi.lg),
      ),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
        minimumSize: const Size.square(MobileUi.target),
        foregroundColor: MobileUi.green,
        padding: const EdgeInsets.symmetric(horizontal: MobileUi.sm),
      )),
    );
  }
}

/// The welcome and login routes have no authenticated app bar.
class _AuthPage extends StatelessWidget {
  const _AuthPage({required this.child, this.welcome = false, this.split = false});
  final Widget child;
  final bool welcome;
  final bool split;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < _AuthStyle.compactHeight;
    return Theme(
      data: _AuthStyle.theme(Theme.of(context)),
      child: Scaffold(
        backgroundColor: MobileUi.pine,
        body: DecoratedBox(
          decoration: _AuthStyle.backdrop,
          child: CustomPaint(
            painter: const _Contours(),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.symmetric(
                    horizontal: MobileUi.edge,
                    vertical: compact ? MobileUi.md : MobileUi.xl,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: split ? _AuthStyle.wideForm : _AuthStyle.width),
                    child: Column(children: [
                      if (!split) ...[
                        _ProductTitle(welcome: welcome, compact: compact),
                        SizedBox(height: compact ? MobileUi.lg : MobileUi.xl),
                      ],
                      child,
                      SizedBox(height: compact ? MobileUi.lg : MobileUi.xl),
                      Text(
                        '${AppConfig.companyName}  ·  v${AppConfig.appVersion}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: MobileUi.mint),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Contours extends CustomPainter {
  const _Contours();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final unit = size.shortestSide;
    for (var i = 0; i < 10; i++) {
      line.color = MobileUi.lime.withValues(alpha: 0.13 - i * 0.01);
      canvas.drawCircle(Offset(size.width * 1.06, -unit * 0.08), unit * 0.32 + i * MobileUi.lg, line);
      canvas.drawCircle(Offset(-unit * 0.18, size.height + unit * 0.08), unit * 0.36 + i * MobileUi.lg, line);
    }
  }

  @override
  bool shouldRepaint(_Contours oldDelegate) => false;
}

class _ProductTitle extends StatelessWidget {
  const _ProductTitle({required this.welcome, required this.compact});
  final bool welcome, compact;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final style = compact
        ? text.titleLarge
        : welcome
            ? text.displaySmall
            : text.headlineMedium;
    return Column(children: [
      if (welcome && !compact) ...[
        const _ShopIllustration(),
        const SizedBox(height: MobileUi.xl),
      ],
      Text(AppConfig.appName,
          textAlign: TextAlign.center,
          style: style?.copyWith(fontWeight: FontWeight.w800, color: Colors.white)),
      if (welcome) ...[
        const SizedBox(height: MobileUi.sm),
        Text(AppConfig.appTagline,
            textAlign: TextAlign.center,
            style: text.labelMedium?.copyWith(color: MobileUi.mint, letterSpacing: 1.2)),
      ],
    ]);
  }
}

class PhoneWelcome extends StatelessWidget {
  const PhoneWelcome({super.key, required this.onSignIn, required this.onRegister});
  final VoidCallback onSignIn, onRegister;

  @override
  Widget build(BuildContext context) {
    final label = Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    return _AuthPage(
      welcome: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton.icon(
          iconAlignment: IconAlignment.end,
          label: const Text('Sign in', textAlign: TextAlign.center),
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: onSignIn,
          style: FilledButton.styleFrom(
            backgroundColor: MobileUi.lime,
            foregroundColor: MobileUi.pine,
            minimumSize: const Size(0, _AuthStyle.actionHeight),
            shape: _AuthStyle.shape,
            textStyle: label,
          ),
        ),
        const SizedBox(height: MobileUi.md),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: MobileUi.mint),
            foregroundColor: Colors.white,
            minimumSize: const Size(0, _AuthStyle.actionHeight),
            shape: _AuthStyle.shape,
            textStyle: label,
          ),
          onPressed: onRegister,
          child: const Text('Register your business', textAlign: TextAlign.center),
        ),
      ]),
    );
  }
}

class _ShopIllustration extends StatelessWidget {
  const _ShopIllustration();
  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: CustomPaint(size: Size(224, 144), painter: _ShopPainter()),
    );
  }
}

class _ShopPainter extends CustomPainter {
  const _ShopPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    void panel(double x, double y, double width, double height, double radius, Color color) {
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, width, height), Radius.circular(radius));
      canvas.drawRRect(rect, paint..color = color);
    }

    canvas.scale(size.width / 224, size.height / 144);
    panel(0, 132, 224, 4, 2, MobileUi.green);
    panel(34, 48, 156, 84, 6, MobileUi.mint);
    panel(34, 48, 156, 28, 6, _AuthStyle.fieldBorder);
    panel(46, 80, 74, 40, 4, _AuthStyle.splash);
    panel(132, 80, 44, 52, 4, MobileUi.pine);
    panel(138, 86, 32, 26, 2, _AuthStyle.splash);
    panel(166, 116, 4, 8, 2, MobileUi.lime);
    panel(44, 116, 78, 6, 3, Colors.white);
    panel(82, 80, 4, 36, 0, MobileUi.mint);
    panel(34, 12, 156, 12, 6, MobileUi.lime);
    for (var i = 0; i < 8; i++) {
      final x = 16.0 + 24 * i;
      final top = 36.0 + 19 * i;
      final color = i.isEven ? Colors.white : MobileUi.lime;
      final awning = Path()
        ..moveTo(top, 24)
        ..lineTo(top + 19, 24)
        ..lineTo(x + 24, 56)
        ..arcToPoint(Offset(x, 56), radius: const Radius.circular(12))
        ..close();
      canvas.drawPath(awning, paint..color = color);
    }
    panel(10, 100, 14, 28, 7, MobileUi.lime);
    panel(6, 118, 22, 14, 3, _AuthStyle.splash);
    panel(184, 116, 32, 16, 2, MobileUi.lime);
    panel(184, 100, 20, 16, 2, Colors.white);
    panel(196, 116, 6, 6, 1, MobileUi.green);
  }

  @override
  bool shouldRepaint(_ShopPainter oldDelegate) => false;
}

/// The existing LoginScreen owns submission, cache checks and navigation.
class PhoneSignIn extends StatelessWidget {
  const PhoneSignIn({
    super.key,
    required this.formKey,
    required this.email,
    required this.clientId,
    required this.username,
    required this.password,
    required this.savedClient,
    required this.byEmail,
    required this.obscure,
    required this.loading,
    required this.workOffline,
    required this.offlineAvailable,
    required this.error,
    required this.onMethodChanged,
    required this.onTogglePassword,
    required this.onOfflineChanged,
    required this.onSubmit,
    required this.onRegister,
    required this.onHelp,
  });
  final GlobalKey<FormState> formKey;
  final TextEditingController email, clientId, username, password;
  final String? savedClient, error;
  final bool byEmail, obscure, loading, workOffline, offlineAvailable;
  final ValueChanged<bool> onMethodChanged, onOfflineChanged;
  final VoidCallback onTogglePassword, onSubmit, onRegister, onHelp;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    final safeWidth = size.width - MediaQuery.paddingOf(context).horizontal;
    final split = size.height < _AuthStyle.compactHeight && safeWidth >= _AuthStyle.minSplitWidth;
    return _AuthPage(
      split: split,
      child: Material(
        color: Colors.white,
        borderRadius: MobileUi.sheetCorners,
        child: Padding(
          padding: split ? _AuthStyle.compactPadding : _AuthStyle.padding,
          child: Form(
            key: formKey,
            child: _SignInLayout(
              split: split,
              title: Semantics(
                  header: true,
                  child: Text(workOffline ? 'Offline sign-in' : (split ? AppConfig.appName : 'Sign in'),
                      style: text.headlineSmall?.copyWith(color: MobileUi.ink, fontWeight: FontWeight.bold))),
              method: workOffline
                  ? null
                  : _LoginMethod(byEmail: byEmail, onChanged: loading ? null : onMethodChanged),
              identity: _IdentityFields(
                  byEmail: byEmail && !workOffline,
                  email: email,
                  clientId: clientId,
                  username: username,
                  savedClient: savedClient,
                  enabled: !loading),
              password: _LoginField(
                  key: const Key('login_password'),
                  label: 'Password',
                  icon: Icons.lock_outline_rounded,
                  controller: password,
                  enabled: !loading,
                  obscure: obscure,
                  onToggle: onTogglePassword,
                  onSubmit: onSubmit),
              offline: offlineAvailable
                  ? _OfflineChoice(offline: workOffline, onChanged: loading ? null : onOfflineChanged)
                  : null,
              error: error == null ? null : _SignInError(message: error!),
              submit: _SubmitButton(offline: workOffline, loading: loading, onSubmit: onSubmit),
              register: _Registration(onRegister: onRegister, onHelp: onHelp, enabled: !loading),
            ),
          ),
        ),
      ),
    );
  }
}

class _SignInLayout extends StatelessWidget {
  const _SignInLayout({
    required this.split,
    required this.title,
    required this.method,
    required this.identity,
    required this.password,
    required this.offline,
    required this.error,
    required this.submit,
    required this.register,
  });
  final bool split;
  final Widget title, identity, password, submit, register;
  final Widget? method, offline, error;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: MobileUi.md);
    const stretch = CrossAxisAlignment.stretch;
    final intro = [
      title,
      if (method != null) ...[const SizedBox(height: MobileUi.lg), method!],
    ];
    final fields = [
      identity,
      SizedBox(height: split ? MobileUi.md : MobileUi.lg),
      password,
    ];
    final actions = [
      if (error != null) ...[gap, error!],
      SizedBox(height: split ? MobileUi.lg : MobileUi.xl),
      submit,
    ];
    final workMode = [
      if (offline != null) ...[gap, offline!]
    ];
    if (!split) {
      return Column(crossAxisAlignment: stretch, children: [
        ...intro,
        SizedBox(height: method == null ? MobileUi.lg : MobileUi.xl),
        ...fields,
        ...workMode,
        ...actions,
        gap,
        register,
      ]);
    }
    return Row(children: [
      Expanded(
          flex: 4,
          child: Column(crossAxisAlignment: stretch, children: [...intro, ...workMode, gap, register])),
      const SizedBox(width: MobileUi.xl),
      Expanded(flex: 5, child: Column(crossAxisAlignment: stretch, children: [...fields, ...actions])),
    ]);
  }
}

class _LoginMethod extends StatelessWidget {
  const _LoginMethod({required this.byEmail, required this.onChanged});
  final bool byEmail;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: MobileUi.soft, borderRadius: MobileUi.cardCorners),
      child: Padding(
        padding: const EdgeInsets.all(MobileUi.xs),
        child: Row(children: [
          for (final email in [true, false])
            Expanded(
                child: Semantics(
              selected: byEmail == email,
              child: AnimatedContainer(
                duration: MobileUi.transition,
                decoration: BoxDecoration(
                  color: byEmail == email ? Colors.white : Colors.transparent,
                  borderRadius: MobileUi.fieldCorners,
                ),
                child: TextButton(
                  key: Key(email ? 'method_email' : 'method_client'),
                  onPressed: onChanged == null
                      ? null
                      : () {
                          if (email == byEmail) return;
                          FocusScope.of(context).unfocus();
                          onChanged!(email);
                        },
                  style: TextButton.styleFrom(
                    foregroundColor: byEmail == email ? MobileUi.green : MobileUi.muted,
                    shape: _AuthStyle.shape,
                  ),
                  child: Text(email ? 'Email' : 'Client ID',
                      textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            )),
        ]),
      ),
    );
  }
}

class _IdentityFields extends StatelessWidget {
  const _IdentityFields(
      {required this.byEmail,
      required this.email,
      required this.clientId,
      required this.username,
      required this.savedClient,
      required this.enabled});
  final TextEditingController email, clientId, username;
  final String? savedClient;
  final bool byEmail, enabled;

  @override
  Widget build(BuildContext context) {
    if (byEmail) {
      return _LoginField(
          key: const Key('login_email'),
          label: 'Email',
          icon: Icons.alternate_email,
          controller: email,
          enabled: enabled,
          keyboard: TextInputType.emailAddress);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (savedClient == null)
        _LoginField(
            key: const Key('login_client_no'),
            label: 'Client ID',
            icon: Icons.business_outlined,
            controller: clientId,
            enabled: enabled,
            hint: 'e.g. SK-12345',
            capitalization: TextCapitalization.characters)
      else
        Container(
          padding: const EdgeInsets.all(MobileUi.md),
          decoration: const BoxDecoration(color: MobileUi.mint, borderRadius: MobileUi.fieldCorners),
          child: Row(children: [
            const Icon(Icons.business_outlined, color: MobileUi.green, size: MobileUi.icon),
            const SizedBox(width: MobileUi.sm),
            Expanded(
                child: Text('Client: $savedClient',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: MobileUi.ink, fontWeight: FontWeight.w600))),
          ]),
        ),
      const SizedBox(height: MobileUi.lg),
      _LoginField(
          key: const Key('login_username'),
          label: 'Username',
          icon: Icons.person_outline_rounded,
          controller: username,
          enabled: enabled),
    ]);
  }
}

class _LoginField extends StatelessWidget {
  const _LoginField(
      {required super.key,
      required this.label,
      required this.icon,
      required this.controller,
      required this.enabled,
      this.hint,
      this.capitalization = TextCapitalization.none,
      this.keyboard = TextInputType.text,
      this.obscure = false,
      this.onToggle,
      this.onSubmit});
  final String label;
  final String? hint;
  final IconData icon;
  final TextEditingController controller;
  final bool enabled, obscure;
  final TextCapitalization capitalization;
  final TextInputType keyboard;
  final VoidCallback? onToggle, onSubmit;

  @override
  Widget build(BuildContext context) {
    final password = onToggle != null;
    return TextFormField(
      controller: controller,
      enabled: enabled,
      obscureText: obscure,
      keyboardType: keyboard,
      enableSuggestions: false,
      autocorrect: false,
      textCapitalization: capitalization,
      textInputAction: password ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: password ? (_) => onSubmit?.call() : null,
      validator: (value) => value == null || value.isEmpty ? '$label is required' : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: MobileUi.icon),
        suffixIcon: password
            ? IconButton(
                tooltip: obscure ? 'Show password' : 'Hide password',
                icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    size: MobileUi.icon),
                onPressed: enabled ? onToggle : null,
              )
            : null,
      ),
    );
  }
}

class _OfflineChoice extends StatelessWidget {
  const _OfflineChoice({required this.offline, required this.onChanged});
  final bool offline;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: MobileUi.sm),
      shape: _AuthStyle.shape,
      tileColor: offline ? _AuthStyle.offlineBg : Colors.transparent,
      value: offline,
      onChanged: onChanged,
      title: Text('Work offline', style: Theme.of(context).textTheme.titleSmall),
      subtitle: offline ? const Text('Use your saved username and password.') : null,
    );
  }
}

class _SignInError extends StatefulWidget {
  const _SignInError({required this.message});
  final String message;
  @override
  State<_SignInError> createState() => _SignInErrorState();
}

class _SignInErrorState extends State<_SignInError> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: 0.5, duration: MobileUi.transition);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(MobileUi.md),
          decoration: const BoxDecoration(color: MobileUi.warningBg, borderRadius: MobileUi.fieldCorners),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.error_outline, color: MobileUi.warning, size: MobileUi.icon),
            const SizedBox(width: MobileUi.sm),
            Expanded(
                child: Text(widget.message,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MobileUi.warning))),
          ]),
        ));
  }
}

class _SubmitButton extends StatelessWidget {
  const _SubmitButton({required this.offline, required this.loading, required this.onSubmit});
  final bool offline, loading;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      key: const Key('btn_login'),
      onPressed: loading ? null : onSubmit,
      style: FilledButton.styleFrom(
        backgroundColor: offline ? _AuthStyle.offlineInk : MobileUi.green,
        disabledBackgroundColor: MobileUi.pine,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, _AuthStyle.actionHeight),
        shape: _AuthStyle.shape,
        textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
      ),
      child: AnimatedSwitcher(
        duration: MobileUi.transition,
        child: loading
            ? const SizedBox.square(
                dimension: MobileUi.icon,
                child: CircularProgressIndicator(
                    semanticsLabel: 'Signing in', strokeWidth: 2, color: Colors.white),
              )
            : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(child: Text(offline ? 'Sign in offline' : 'Sign in', textAlign: TextAlign.center)),
                const SizedBox(width: MobileUi.sm),
                const Icon(Icons.arrow_forward_rounded, size: MobileUi.icon),
              ]),
      ),
    );
  }
}

class _Registration extends StatelessWidget {
  const _Registration({required this.onRegister, required this.onHelp, required this.enabled});
  final VoidCallback onRegister, onHelp;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    return Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text('New to ${AppConfig.shortName}?',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MobileUi.muted)),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: TextButton(onPressed: enabled ? onRegister : null, child: const Text('Register'))),
        IconButton(
            onPressed: enabled ? onHelp : null,
            tooltip: 'What is registration?',
            icon: const Icon(Icons.help_outline_rounded, color: MobileUi.muted, size: MobileUi.icon)),
      ]),
    ]);
  }
}
