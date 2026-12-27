part of 'phone_auth.dart';

/// Routes inserted in the root overlay don't inherit the sign-in page's Theme.
class PhoneAuthDialog extends StatelessWidget {
  const PhoneAuthDialog({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    required this.action,
    this.onAction,
    this.allowClose = false,
  });
  final String title, action;
  final IconData icon;
  final Widget child;
  final VoidCallback? onAction;
  final bool allowClose;

  @override
  Widget build(BuildContext context) {
    final theme = _AuthStyle.theme(Theme.of(context));
    return Theme(
      data: theme,
      child: Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shape: const RoundedRectangleBorder(borderRadius: MobileUi.sheetCorners),
        insetPadding: const EdgeInsets.all(MobileUi.edge),
        constraints: const BoxConstraints(maxWidth: _AuthStyle.width),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(MobileUi.edge),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  _AuthBadge(icon: icon),
                  const Spacer(),
                  if (allowClose)
                    IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, color: MobileUi.muted)),
                ]),
                const SizedBox(height: MobileUi.lg),
                Text(title,
                    style: theme.textTheme.titleLarge
                        ?.copyWith(color: MobileUi.pine, fontWeight: FontWeight.bold)),
                const SizedBox(height: MobileUi.sm),
                DefaultTextStyle(
                  style: theme.textTheme.bodyMedium!.copyWith(color: MobileUi.muted, height: 1.4),
                  child: child,
                ),
                const SizedBox(height: MobileUi.edge),
                FilledButton(
                  onPressed: onAction ?? () => Navigator.of(context).pop(),
                  child: Text(action, textAlign: TextAlign.center),
                ),
              ]),
        ),
      ),
    );
  }
}

class _AuthBadge extends StatelessWidget {
  const _AuthBadge({required this.icon});
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
        width: MobileUi.target,
        height: MobileUi.target,
        decoration: const BoxDecoration(borderRadius: MobileUi.cardCorners, color: MobileUi.mint),
        child: Icon(icon, color: MobileUi.green, size: MobileUi.xl),
      );
}

class PhoneRegistrationHelp extends StatelessWidget {
  const PhoneRegistrationHelp({super.key, required this.onRegister});
  final VoidCallback onRegister;
  @override
  Widget build(BuildContext context) => PhoneAuthDialog(
        icon: Icons.storefront_outlined,
        title: 'Registering your business',
        allowClose: true,
        action: 'Register Now',
        onAction: onRegister,
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              'Register once to create a private account for your business. You’ll set up your company, first location and administrator login.'),
          SizedBox(height: MobileUi.md),
          Text('You’ll get a Client ID that identifies your business when your team signs in.'),
          SizedBox(height: MobileUi.lg),
          _AuthNote(title: 'Already registered?', text: 'Ask your administrator for sign-in details.'),
        ]),
      );
}

class _AuthNote extends StatelessWidget {
  const _AuthNote({required this.text, this.title});
  final String text;
  final String? title;
  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(MobileUi.lg),
      decoration: const BoxDecoration(color: MobileUi.mint, borderRadius: MobileUi.fieldCorners),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null) ...[
          Text(title!, style: type.titleSmall?.copyWith(color: MobileUi.pine, fontWeight: FontWeight.bold)),
          const SizedBox(height: MobileUi.xs),
        ],
        Text(text, style: type.bodyMedium?.copyWith(color: MobileUi.pine, height: 1.4)),
      ]),
    );
  }
}

class PhoneRegistration extends StatelessWidget {
  const PhoneRegistration(
      {super.key,
      required this.step,
      required this.form,
      required this.back,
      required this.next,
      required this.error,
      required this.busy});
  final int step;
  final Widget form;
  final VoidCallback back, next;
  final String? error;
  final bool busy;

  static const _titles = [
    'About your business',
    'Company details',
    'Your first location',
    'Accounting setup',
    'Administrator account'
  ];
  static const labels = {
    'Business / Trading Company Name': 'Business name',
    'Contact Person Name': 'Contact name',
    'Location Name (e.g. Main Store)': 'Location name',
    'Short Name (max 8 chars)': 'Short name (up to 8)',
    'Base Currency (books kept in)': 'Base currency',
    'Other Currency You Want to See Reports In': 'Reporting currency',
  };

  @override
  Widget build(BuildContext context) {
    final theme = _AuthStyle.theme(Theme.of(context));
    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: MobileUi.canvas,
        appBar: AppBar(
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: MobileUi.pine,
          foregroundColor: Colors.white,
          leading: IconButton(
            tooltip: step == 0 ? 'Close' : 'Back',
            onPressed: busy ? null : back,
            icon: Icon(step == 0 ? Icons.close_rounded : Icons.arrow_back_rounded),
          ),
          title: Text('Register your business',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            key: ValueKey(step),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(MobileUi.edge),
            child: Center(
                child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _AuthStyle.width),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _RegistrationStep(step: step, count: _titles.length, title: _titles[step]),
                const SizedBox(height: MobileUi.edge),
                form,
                if (error != null) ...[
                  const SizedBox(height: MobileUi.md),
                  _SignInError(message: error!),
                ],
                const SizedBox(height: MobileUi.xl),
                FilledButton(
                  onPressed: busy ? null : next,
                  child: busy
                      ? const SizedBox.square(
                          dimension: MobileUi.icon,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2, semanticsLabel: 'Registering'))
                      : Text(step == _titles.length - 1 ? 'Complete Registration' : 'Continue',
                          textAlign: TextAlign.center),
                ),
              ]),
            )),
          ),
        ),
      ),
    );
  }
}

class _RegistrationStep extends StatelessWidget {
  const _RegistrationStep({required this.step, required this.count, required this.title});
  final int step, count;
  final String title;
  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text('Step ${step + 1} of $count', style: type.labelLarge?.copyWith(color: MobileUi.green)),
        const SizedBox(width: MobileUi.lg),
        for (int i = 0; i < count; i++)
          Expanded(
              child: Container(
            margin: const EdgeInsets.only(left: MobileUi.xs),
            height: MobileUi.xs,
            decoration: BoxDecoration(
              borderRadius: MobileUi.fieldCorners,
              color: i <= step ? MobileUi.green : MobileUi.border,
            ),
          )),
      ]),
      const SizedBox(height: MobileUi.md),
      Text(title, style: type.titleLarge?.copyWith(color: MobileUi.pine, fontWeight: FontWeight.bold)),
    ]);
  }
}

class PhoneRegistrationDone extends StatelessWidget {
  const PhoneRegistrationDone(
      {super.key, required this.clientNo, required this.onCopy, required this.onLogin});
  final String clientNo;
  final VoidCallback onCopy, onLogin;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return _AuthPage(
        child: _AuthCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Center(child: _AuthBadge(icon: Icons.check_circle_outline_rounded)),
      const SizedBox(height: MobileUi.lg),
      Text('Registration complete',
          textAlign: TextAlign.center,
          style: theme.titleLarge?.copyWith(color: MobileUi.pine, fontWeight: FontWeight.bold)),
      const SizedBox(height: MobileUi.sm),
      Text('Your 30-day free trial has started.',
          textAlign: TextAlign.center, style: theme.bodyMedium?.copyWith(color: MobileUi.muted)),
      const SizedBox(height: MobileUi.xl),
      const Text('Your Client ID', textAlign: TextAlign.center),
      SelectableText(clientNo,
          textAlign: TextAlign.center,
          style: theme.headlineSmall?.copyWith(color: MobileUi.pine, fontWeight: FontWeight.bold)),
      TextButton.icon(
          onPressed: onCopy, icon: const Icon(Icons.copy_rounded), label: const Text('Copy to Clipboard')),
      const SizedBox(height: MobileUi.md),
      const _AuthNote(
          text:
              'Save this ID to sign in with a username. You can also sign in with your email and password.'),
      const SizedBox(height: MobileUi.edge),
      FilledButton(onPressed: onLogin, child: const Text('Go to Sign In')),
    ])));
  }
}

class _AuthCard extends StatelessWidget {
  const _AuthCard({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(MobileUi.edge),
        decoration: const BoxDecoration(color: Colors.white, borderRadius: MobileUi.sheetCorners),
        child: child,
      );
}

class PhoneFieldHelp extends StatelessWidget {
  const PhoneFieldHelp({super.key, required this.label, required this.message});
  final String label, message;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'About $label',
        icon: const Icon(Icons.info_outline_rounded, color: MobileUi.green, size: MobileUi.icon),
        onPressed: () {
          FocusScope.of(context).unfocus();
          showDialog<void>(
            context: context,
            builder: (_) => PhoneAuthDialog(
              icon: Icons.info_outline_rounded,
              title: label,
              action: 'Got it',
              child: Text(message),
            ),
          );
        },
      );
}

class PhoneCompanyNote extends StatelessWidget {
  const PhoneCompanyNote({super.key, required this.name});
  final String name;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: MobileUi.lg),
        child: _AuthNote(
            title: name,
            text: 'Your company can use the same name as your business. You can add other companies later.'),
      );
}

class PhoneDialCode extends StatelessWidget {
  const PhoneDialCode({super.key, required this.code});
  final String code;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: MobileUi.md),
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: MobileUi.soft, borderRadius: MobileUi.fieldCorners),
        child: Text(code, style: Theme.of(context).textTheme.titleSmall),
      );
}

class PhoneAccountingIntro extends StatelessWidget {
  const PhoneAccountingIntro({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: MobileUi.md),
        child: Text('Check that the selected accounting standard matches your business.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MobileUi.muted, height: 1.4)),
      );
}

class PhoneAccountingNote extends StatelessWidget {
  const PhoneAccountingNote({super.key});
  @override
  Widget build(BuildContext context) => const _AuthNote(
        text: 'Registration sets up your chart of accounts, default tax rates and first financial year.',
      );
}

class PhoneAccountingOption extends StatelessWidget {
  const PhoneAccountingOption(
      {super.key,
      required this.value,
      required this.title,
      required this.subtitle,
      required this.selected,
      required this.onTap});
  final String value, title, subtitle;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Material(
      color: selected ? MobileUi.mint : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: MobileUi.cardCorners,
        side: BorderSide(color: selected ? MobileUi.green : MobileUi.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: MobileUi.cardCorners,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(MobileUi.xs, MobileUi.md, MobileUi.lg, MobileUi.md),
          child: Row(children: [
            Radio<String>(value: value, activeColor: MobileUi.green),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: type.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: MobileUi.xs),
              Text(subtitle, style: type.bodySmall?.copyWith(color: MobileUi.muted, height: 1.4)),
            ])),
          ]),
        ),
      ),
    );
  }
}

class PhoneSyncStatus extends StatelessWidget {
  const PhoneSyncStatus(
      {super.key, required this.total, required this.done, required this.errors, required this.onContinue});
  final int total, done;
  final List<String>? errors;
  final VoidCallback onContinue;
  @override
  Widget build(BuildContext context) {
    final pending = errors == null;
    final failed = errors?.isNotEmpty ?? false;
    final type = Theme.of(context).textTheme;
    return _AuthPage(
        child: _AuthCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(
          child: _AuthBadge(
              icon: pending
                  ? Icons.cloud_upload_outlined
                  : failed
                      ? Icons.cloud_off_outlined
                      : Icons.cloud_done_outlined)),
      const SizedBox(height: MobileUi.lg),
      Text(pending ? 'Syncing offline work…' : '$done of $total synced',
          textAlign: TextAlign.center,
          style: type.titleLarge?.copyWith(color: MobileUi.pine, fontWeight: FontWeight.bold)),
      const SizedBox(height: MobileUi.sm),
      if (pending) ...[
        Text(total == 0 ? 'Preparing…' : '$done of $total documents', textAlign: TextAlign.center),
        const SizedBox(height: MobileUi.lg),
        LinearProgressIndicator(
            value: total == 0 ? null : done / total, color: MobileUi.green, backgroundColor: MobileUi.soft),
      ] else if (failed) ...[
        const Text('These documents are still pending. They’ll retry the next time you sign in online.'),
        for (final error in errors!)
          Padding(
              padding: const EdgeInsets.only(top: MobileUi.sm),
              child: Text(error, style: type.bodyMedium?.copyWith(color: MobileUi.warning))),
        const SizedBox(height: MobileUi.edge),
        FilledButton(
            onPressed: onContinue, child: const Text('Continue to Dashboard', textAlign: TextAlign.center)),
      ] else
        const Text('Redirecting to dashboard…', textAlign: TextAlign.center),
    ])));
  }
}
