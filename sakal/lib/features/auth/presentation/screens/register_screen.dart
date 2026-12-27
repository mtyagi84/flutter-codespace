import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/services/local_storage.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/mobile_ui.dart';
import '../../../../core/utils/responsive.dart';
import 'phone_auth.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  bool get _phone => Responsive.isMobile(context);
  int _step = 0;
  bool _loading = false;
  String? _error;
  String? _clientNo;

  // Step 0 — Business Info
  final _key0 = GlobalKey<FormState>();
  final _businessNameCtrl = TextEditingController();
  String _country         = _countryOptions.first;
  final _contactNameCtrl  = TextEditingController();
  final _emailCtrl        = TextEditingController();
  final _phoneCtrl        = TextEditingController();

  // Step 1 — Company
  final _key1 = GlobalKey<FormState>();
  final _companyNameCtrl  = TextEditingController();
  final _companyShortCtrl = TextEditingController();
  String _baseCurrency  = 'USD';
  String _localCurrency = 'CDF';

  // Step 2 — Location
  final _key2 = GlobalKey<FormState>();
  final _locationNameCtrl  = TextEditingController();
  final _locationShortCtrl = TextEditingController();
  String _locationType = 'STORE';

  // Step 3 — Accounting Setup (Chart of Accounts standard + Financial
  // Year start). Chained into fn_register_client's own registration flow
  // via fn_complete_accounting_setup right after the account is created --
  // this used to be a wholly separate, later, easy-to-miss manual step on
  // accounting_setup_screen.dart; that screen stays as a fallback for any
  // tenant that skips this step (or a pre-existing tenant from before this
  // change), but a fresh registration completes it inline now.
  String _accountingStd = 'INDIAN';
  bool   _accountingStdTouched = false;
  int    _fyStartMonth = 1;

  // Step 4 — Admin User
  final _key3 = GlobalKey<FormState>();
  final _adminNameCtrl  = TextEditingController();
  final _adminEmailCtrl = TextEditingController();
  final _usernameCtrl   = TextEditingController();
  final _passwordCtrl   = TextEditingController();
  final _confirmCtrl    = TextEditingController();
  bool _obscurePass    = true;
  bool _obscureConfirm = true;

  static const _currencies = ['USD', 'EUR', 'GBP', 'ZAR', 'CDF', 'ZMW', 'NGN', 'KES', 'INR'];

  // Friendly label -> raw value stored (and sent to fn_register_client's
  // p_location_type, which just upper()/trim()s whatever string it gets —
  // no CHECK constraint on ric_locations.location_type, confirmed live).
  static const _locationTypes = <String, String>{
    'Store': 'STORE',
    'Warehouse': 'WAREHOUSE',
    'Office': 'OFFICE',
    'Retail Shop': 'RETAIL_SHOP',
  };

  // Step 0 — the 4 countries this app's own accounting standards/currencies
  // actually support today (India/Zambia/DRC map directly to Step 3's own
  // 3 accounting standards; UAE added per direct user request).
  static const _countryOptions = ['India', 'Zambia', 'United Arab Emirates', 'Democratic Republic of Congo'];
  static const _countryDialCodes = {
    'India': '+91',
    'Zambia': '+260',
    'United Arab Emirates': '+971',
    'Democratic Republic of Congo': '+243',
  };
  // National-number digit count expected per country — a light sanity
  // check (right length), not a full international-phone-number library.
  static const _countryPhoneDigits = {
    'India': 10,
    'Zambia': 9,
    'United Arab Emirates': 9,
    'Democratic Republic of Congo': 9,
  };

  @override
  void dispose() {
    _businessNameCtrl.dispose();
    _contactNameCtrl.dispose();  _emailCtrl.dispose();
    _phoneCtrl.dispose();        _companyNameCtrl.dispose();
    _companyShortCtrl.dispose(); _locationNameCtrl.dispose();
    _locationShortCtrl.dispose(); _adminNameCtrl.dispose();
    _adminEmailCtrl.dispose();
    _usernameCtrl.dispose();     _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  bool _validateStep() {
    // Step 3 (Accounting Setup) is dropdown-only -- always a valid value,
    // no Form/GlobalKey needed.
    if (_step == 3) return true;
    final keys = [_key0, _key1, _key2, null, _key3];
    final key = keys[_step];
    if (key == null) return true;
    return key.currentState!.validate();
  }

  void _next() {
    setState(() => _error = null);
    if (!_validateStep()) return;
    if (_step == 4) {
      _submit();
    } else {
      setState(() => _step++);
    }
  }

  static const _accountingStdByCurrency = {
    'CDF': 'OHADA',
    'ZMW': 'ZAMBIA',
    'INR': 'INDIAN',
  };

  void _onLocalCurrencyChanged(String? v) {
    if (v == null) return;
    setState(() {
      _localCurrency = v;
      if (!_accountingStdTouched) {
        _accountingStd = _accountingStdByCurrency[v] ?? _accountingStd;
      }
    });
  }

  void _back() {
    setState(() { _step--; _error = null; });
  }

  Future<void> _submit() async {
    setState(() => _loading = true);
    try {
      final res = await DioClient.instance.post('/rpc/fn_register_client', data: {
        'p_business_name':  _businessNameCtrl.text.trim(),
        'p_country':        _country,
        'p_contact_name':   _contactNameCtrl.text.trim(),
        'p_email':          _emailCtrl.text.trim(),
        'p_phone':          '${_countryDialCodes[_country]}${_phoneCtrl.text.trim()}',
        'p_company_name':   _companyNameCtrl.text.trim(),
        'p_company_short':  _companyShortCtrl.text.trim(),
        'p_base_currency':  _baseCurrency,
        'p_local_currency': _localCurrency,
        'p_location_name':  _locationNameCtrl.text.trim(),
        'p_location_short': _locationShortCtrl.text.trim(),
        'p_location_type':  _locationType,
        'p_admin_name':     _adminNameCtrl.text.trim(),
        'p_admin_email':    _adminEmailCtrl.text.trim(),
        'p_username':       _usernameCtrl.text.trim(),
        'p_password':       _passwordCtrl.text,
      });
      final data = res.data as Map<String, dynamic>;
      await LocalStorage.saveClientSession(
        clientNo: data['client_no'] as String,
        clientId: data['client_id'] as String,
      );

      // Best-effort: the company/location/admin above are already fully
      // created regardless of what happens here. If this fails for any
      // reason, the tenant still lands on accounting_setup_screen.dart's
      // own fallback form the first time they open the app -- never block
      // the "Registration Complete" screen on this step.
      try {
        await DioClient.instance.post('/rpc/fn_complete_accounting_setup', data: {
          'p_client_id':      data['client_id'],
          'p_company_id':     data['company_id'],
          'p_accounting_std': _accountingStd,
          'p_fy_start_month': _fyStartMonth,
          'p_fy_start_day':   1,
        });
      } catch (_) {
        // Swallowed deliberately -- see comment above.
      }

      setState(() { _clientNo = data['client_no'] as String; _step = 5; });
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] as String? ?? '';
      setState(() => _error = switch (msg) {
            _ when msg.contains('ADMIN_EMAIL_EXISTS') => 'That administrator email is already in use by another account. Please use a different one.',
            _ when msg.contains('EMAIL_EXISTS') => 'This email is already registered. Please sign in instead.',
            _ => 'Registration failed. Please check your details and try again.',
          });
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_phone) {
      if (_step == 5) {
        return PhoneRegistrationDone(
          clientNo: _clientNo ?? '',
          onCopy: () {
            Clipboard.setData(ClipboardData(text: _clientNo ?? ''));
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              backgroundColor: MobileUi.pine,
              content: Text('Client ID copied', style: TextStyle(color: Colors.white)),
              duration: Duration(seconds: 2),
            ));
          },
          onLogin: () => context.go(RouteNames.login),
        );
      }
      return PhoneRegistration(
        step: _step,
        form: _buildStepContent(),
        back: _step == 0 ? () => context.go(RouteNames.landing) : _back,
        next: _next,
        busy: _loading,
        error: _error,
      );
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _step < 5
          ? AppBar(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              title: const Text('Register Your Business',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              leading: _step > 0
                  ? IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: _back,
                    )
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => context.go(RouteNames.landing),
                    ),
            )
          : null,
      body: _step == 5 ? _buildSuccess() : _buildForm(),
    );
  }

  Widget _buildForm() {
    return Column(
      children: [
        _StepIndicator(current: _step, total: 5),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_error != null)
                      _ErrorBanner(message: _error!),
                    _buildStepContent(),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _next,
                        child: _loading
                            ? const SizedBox(
                                width: 20, height: 20,
                                child: CircularProgressIndicator(
                                    color: Colors.white, strokeWidth: 2))
                            : Text(_step == 4 ? 'Complete Registration' : 'Continue',
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStepContent() {
    switch (_step) {
      case 0: return _buildStep0();
      case 1: return _buildStep1();
      case 2: return _buildStep2();
      case 3: return _buildStepAccounting();
      case 4: return _buildStep3();
      default: return const SizedBox.shrink();
    }
  }

  Widget _buildStepAccounting() {
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_phone) _stepTitle('Accounting Setup'),
        if (_phone) const PhoneAccountingIntro() else ...[
        const Text('Accounting Standard',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        const SizedBox(height: 4),
        const Text('Pre-selected from your local currency -- change it if this business follows a different standard.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        const SizedBox(height: 10),
        ],
        RadioGroup<String>(
          groupValue: _accountingStd,
          onChanged: (v) { if (v != null) setState(() { _accountingStd = v; _accountingStdTouched = true; }); },
          child: Column(children: [
            _accountingStdCard('OHADA', 'OHADA / SYSCOHADA', 'For DRC and Francophone Africa.'),
            const SizedBox(height: 8),
            _accountingStdCard('INDIAN', 'Indian Accounting Standards', 'Assets / Liabilities / Equity / Revenue / Expense.'),
            const SizedBox(height: 8),
            _accountingStdCard('ZAMBIA', 'Zambia (IFRS for SMEs)', 'Assets / Liabilities / Equity / Revenue / Expense, with VAT and PAYE/NAPSA.'),
          ]),
        ),
        const SizedBox(height: 24),
        if (_phone) const Text('Financial year start month') else
        const Text('Financial Year Start Month',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          initialValue: _fyStartMonth,
          isExpanded: _phone,
          dropdownColor: _phone ? Colors.white : null,
          borderRadius: _phone ? MobileUi.fieldCorners : null,
          decoration: const InputDecoration(isDense: true),
          items: List.generate(12, (i) => DropdownMenuItem(value: i + 1, child: Text(months[i]))),
          onChanged: (v) => setState(() => _fyStartMonth = v!),
        ),
        const SizedBox(height: 12),
        if (_phone) const PhoneAccountingNote() else Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(8)),
          child: const Row(children: [
            Icon(Icons.info_outline, size: 16, color: AppColors.textSecondary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'A ready-to-use Chart of Accounts, default tax rates, and your first Financial Year will be set up automatically once you complete registration.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _accountingStdCard(String value, String title, String subtitle) {
    final selected = _accountingStd == value;
    if (_phone) {
      return PhoneAccountingOption(
        value: value, title: title, subtitle: subtitle, selected: selected,
        onTap: () => setState(() { _accountingStd = value; _accountingStdTouched = true; }),
      );
    }
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() { _accountingStd = value; _accountingStdTouched = true; }),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: selected ? AppColors.primary : AppColors.border, width: selected ? 2 : 1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Radio<String>(value: value),
          const SizedBox(width: 4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: selected ? AppColors.primary : AppColors.textPrimary)),
              Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _buildStep0() {
    return Form(
      key: _key0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_phone) _stepTitle('About Your Business'),
          _field(_businessNameCtrl, 'Business / Trading Company Name', required: true),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: DropdownButtonFormField<String>(
              initialValue: _country,
              isExpanded: _phone,
              itemHeight: _phone ? null : kMinInteractiveDimension,
              dropdownColor: _phone ? Colors.white : null,
              borderRadius: _phone ? MobileUi.fieldCorners : null,
              decoration: const InputDecoration(labelText: 'Country'),
              items: _countryOptions.map((c) => DropdownMenuItem(value: c,
                child: Text(c, maxLines: _phone ? 3 : null, overflow: _phone ? TextOverflow.ellipsis : null))).toList(),
              onChanged: (v) => setState(() => _country = v!),
            ),
          ),
          _field(_contactNameCtrl, 'Contact Person Name', required: true),
          _field(_emailCtrl, 'Email Address',
              required: true,
              keyboardType: TextInputType.emailAddress,
              validator: (v) {
                if (v == null || v.isEmpty) return 'Email is required';
                if (!v.contains('@') || !v.contains('.')) return 'Enter a valid email';
                return null;
              }),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_phone) PhoneDialCode(code: _countryDialCodes[_country] ?? '') else Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.textSecondary.withValues(alpha: 0.4)),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(_countryDialCodes[_country] ?? '', style: const TextStyle(fontSize: 15)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Phone Number'),
                      validator: (v) {
                        if (v == null || v.isEmpty) return null; // phone stays optional, matches today
                        final expected = _countryPhoneDigits[_country];
                        if (expected != null && v.length != expected) return 'Enter $expected digits for $_country';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep1() {
    return Form(
      key: _key1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_phone) _stepTitle('Company Details'),
          if (_phone) PhoneCompanyNote(name: _businessNameCtrl.text) else Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              const Icon(Icons.business_outlined, size: 16, color: AppColors.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Business / Trading Company Name: ${_businessNameCtrl.text}',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
              ),
              const Tooltip(
                message: 'This is the overall business you registered on the previous step. '
                    '"Company Name" below is a specific operating company under it — most '
                    'businesses use the same name for both, but you can add more companies '
                    'under the same business later.',
                triggerMode: TooltipTriggerMode.tap,
                child: Icon(Icons.info_outline, size: 16, color: AppColors.textSecondary),
              ),
            ]),
          ),
          _field(_companyNameCtrl, 'Company Name',
              required: true,
              helpText: 'This specific operating company under your business — you can add more companies under the same business later. Most businesses use the same name here.'),
          _field(_companyShortCtrl, 'Short Name (max 8 chars)',
              required: true,
              validator: (v) {
                if (v == null || v.isEmpty) return 'Short name is required';
                if (v.length > 8) return 'Max 8 characters';
                return null;
              }),
          const SizedBox(height: 8),
          _dropdownField(
            label: 'Base Currency (books kept in)',
            value: _baseCurrency,
            items: _currencies,
            onChanged: (v) => setState(() => _baseCurrency = v!),
          ),
          const SizedBox(height: 16),
          _dropdownField(
            label: 'Other Currency You Want to See Reports In',
            value: _localCurrency,
            items: _currencies,
            onChanged: _onLocalCurrencyChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildStep2() {
    return Form(
      key: _key2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_phone) _stepTitle('Your First Location'),
          _field(_locationNameCtrl, 'Location Name (e.g. Main Store)', required: true),
          _field(_locationShortCtrl, 'Short Name (max 8 chars)',
              required: true,
              validator: (v) {
                if (v == null || v.isEmpty) return 'Short name is required';
                if (v.length > 8) return 'Max 8 characters';
                return null;
              }),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _locationType,
            isExpanded: _phone,
            dropdownColor: _phone ? Colors.white : null,
            borderRadius: _phone ? MobileUi.fieldCorners : null,
            decoration: const InputDecoration(labelText: 'Location Type'),
            items: _locationTypes.entries.map((e) => DropdownMenuItem(value: e.value, child: Text(e.key))).toList(),
            onChanged: (v) => setState(() => _locationType = v!),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3() {
    return Form(
      key: _key3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_phone) _stepTitle('Administrator Account'),
          _field(_adminNameCtrl, 'Full Name', required: true),
          _field(_adminEmailCtrl, 'Email Address',
              required: true,
              keyboardType: TextInputType.emailAddress,
              helpText: 'The administrator\'s own sign-in email — this can be different from the business contact email on Step 1.',
              validator: (v) {
                if (v == null || v.isEmpty) return 'Email is required';
                if (!v.contains('@') || !v.contains('.')) return 'Enter a valid email';
                return null;
              }),
          _field(_usernameCtrl, 'Username',
              required: true,
              validator: (v) {
                if (v == null || v.isEmpty) return 'Username is required';
                if (v.contains(' ')) return 'No spaces allowed';
                if (v.length < 3) return 'At least 3 characters';
                return null;
              }),
          TextFormField(
            controller: _passwordCtrl,
            obscureText: _obscurePass,
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                tooltip: _phone ? (_obscurePass ? 'Show password' : 'Hide password') : null,
                icon: Icon(_obscurePass
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscurePass = !_obscurePass),
              ),
            ),
            validator: (v) {
              if (v == null || v.isEmpty) return 'Password is required';
              if (v.length < 6) return 'At least 6 characters';
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmCtrl,
            obscureText: _obscureConfirm,
            decoration: InputDecoration(
              labelText: 'Confirm Password',
              suffixIcon: IconButton(
                tooltip: _phone ? (_obscureConfirm ? 'Show confirmation' : 'Hide confirmation') : null,
                icon: Icon(_obscureConfirm
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
                onPressed: () =>
                    setState(() => _obscureConfirm = !_obscureConfirm),
              ),
            ),
            validator: (v) {
              if (v != _passwordCtrl.text) return 'Passwords do not match';
              return null;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSuccess() {
    return Scaffold(
      backgroundColor: AppColors.primary,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle_outline,
                      size: 72, color: Colors.white),
                  const SizedBox(height: 24),
                  const Text(
                    'Registration Complete!',
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: Colors.white),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your 30-day free trial has started.',
                    style: TextStyle(
                        fontSize: 14, color: Colors.white.withValues(alpha: 0.7)),
                  ),
                  const SizedBox(height: 40),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        const Text('Your Client ID',
                            style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w500)),
                        const SizedBox(height: 8),
                        Text(
                          _clientNo ?? '',
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                            letterSpacing: 4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(
                                ClipboardData(text: _clientNo ?? ''));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Client ID copied'),
                                  duration: Duration(seconds: 2)),
                            );
                          },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Copy to Clipboard'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.secondary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.secondary, width: 1),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline,
                            color: AppColors.secondary, size: 18),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Save this Client ID — you can sign in with just your '
                            'email and password day to day, or use this Client ID '
                            'with a username if you ever need to (e.g. a teammate '
                            'sharing a login).',
                            style: TextStyle(
                                fontSize: 13, color: Colors.white70),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: () => context.go(RouteNames.login),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.secondary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('Go to Sign In',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Text(title,
          style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary)),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    bool required = false,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    String? helpText,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: ctrl,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: _phone ? PhoneRegistration.labels[label] ?? label : label,
          suffixIcon: helpText == null
              ? null
              : _phone ? PhoneFieldHelp(label: label, message: helpText)
              : Tooltip(
                  message: helpText,
                  triggerMode: TooltipTriggerMode.tap,
                  child: const Icon(Icons.info_outline, size: 18, color: AppColors.textSecondary),
                ),
        ),
        validator: validator ??
            (required
                ? (v) => (v == null || v.isEmpty) ? '$label is required' : null
                : null),
      ),
    );
  }

  Widget _dropdownField({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: _phone,
      dropdownColor: _phone ? Colors.white : null,
      borderRadius: _phone ? MobileUi.fieldCorners : null,
      decoration: InputDecoration(labelText: _phone ? PhoneRegistration.labels[label] ?? label : label),
      items: items
          .map((e) => DropdownMenuItem(value: e, child: Text(e)))
          .toList(),
      onChanged: onChanged,
    );
  }
}

class _StepIndicator extends StatelessWidget {
  final int current;
  final int total;

  const _StepIndicator({required this.current, required this.total});

  @override
  Widget build(BuildContext context) {
    final labels = ['Business', 'Company', 'Location', 'Accounting', 'Admin'];
    return Container(
      color: AppColors.primary,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
      child: Row(
        children: List.generate(total, (i) {
          final done    = i < current;
          final active  = i == current;
          return Expanded(
            child: Row(
              children: [
                Column(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: done
                          ? AppColors.positive
                          : active
                              ? Colors.white
                              : Colors.white24,
                      child: done
                          ? const Icon(Icons.check, size: 14, color: Colors.white)
                          : Text('${i + 1}',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: active
                                      ? AppColors.primary
                                      : Colors.white54)),
                    ),
                    const SizedBox(height: 4),
                    Text(labels[i],
                        style: TextStyle(
                            fontSize: 10,
                            color: active || done
                                ? Colors.white
                                : Colors.white38)),
                  ],
                ),
                if (i < total - 1)
                  Expanded(
                    child: Container(
                      height: 1.5,
                      margin: const EdgeInsets.only(bottom: 20),
                      color: done ? AppColors.positive : Colors.white24,
                    ),
                  ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.negative.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.negative.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.negative, size: 18),
          const SizedBox(width: 10),
          Expanded(
              child: Text(message,
                  style: const TextStyle(
                      color: AppColors.negative, fontSize: 13))),
        ],
      ),
    );
  }
}
