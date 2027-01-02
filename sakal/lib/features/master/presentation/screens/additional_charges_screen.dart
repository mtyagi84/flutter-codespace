import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/master_touch.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';

part 'additional_charges_phone.dart';

/// Shared Sales+Purchase charge type master (freight, loading, handling…).
/// See backend/migrations/031_purchase_orders.sql — rim_additional_charges.
class AdditionalChargesScreen extends ConsumerStatefulWidget {
  const AdditionalChargesScreen({super.key});

  @override
  ConsumerState<AdditionalChargesScreen> createState() => _AdditionalChargesScreenState();
}

class _AdditionalChargesScreenState extends ConsumerState<AdditionalChargesScreen>
    with ScreenPermissionMixin<AdditionalChargesScreen>, ScreenHeaderMixin<AdditionalChargesScreen> {
  @override String get screenName => '/master/additional-charges';

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final offline = ref.read(sessionProvider)?.offlineMode ?? false;
    if (Responsive.isMobile(context)) {
      return ScreenHeaderInfo(
          title: 'Additional charges', subtitle: '${_rows.length} charge types', mobileBackgroundColor: pine);
    }
    return ScreenHeaderInfo(
      title: 'Additional Charges',
      helpText: 'Shared charge types for Sales and Purchase — freight, loading, handling, insurance…',
      actions: (canAdd && !offline)
          ? [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ElevatedButton.icon(
                  onPressed: () => _openDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add Charge'),
                ),
              ),
            ]
          : const [],
    );
  }

  List<Map<String, dynamic>> _rows  = [];
  List<Map<String, dynamic>> _taxes = [];
  bool    _loading = true;
  String? _error;

  final _searchCtrl = TextEditingController();
  String? _statusTab;
  void _updatePhone(VoidCallback update) => setState(update);

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        DioClient.instance.get('/rim_additional_charges', queryParameters: {
          'client_id':  'eq.${session.clientId}',
          'company_id': 'eq.${session.companyId}',
          'is_deleted': 'eq.false',
          'select':     '*,tax:rim_taxes!tax_id(tax_code,tax_name),'
              'account:rim_accounts!default_gl_account_id(account_code,account_name)',
          'order':      'sort_order.asc,charge_code.asc',
        }),
        DioClient.instance.get('/rim_taxes', queryParameters: {
          'client_id':  'eq.${session.clientId}',
          'company_id': 'eq.${session.companyId}',
          'is_deleted': 'eq.false',
          'is_active':  'eq.true',
          'select':     'id,tax_code,tax_name',
          'order':      'tax_code.asc',
        }),
      ]);
      if (mounted) {
        setState(() {
          _rows    = List<Map<String, dynamic>>.from(results[0].data as List);
          _taxes   = List<Map<String, dynamic>>.from(results[1].data as List);
          _loading = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('AdditionalChargesLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load the additional charges'); });
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      showMasterProblem(context, 'Additional charges', msg);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.negative));
  }

  /// Saves a charge type; true when saved. The form closes itself.
  Future<bool> _save(Map<String, dynamic> payload, {required Map<String, dynamic>? existing}) async {
    final session = ref.read(sessionProvider)!;
    final now     = DateTime.now().toUtc().toIso8601String();
    final id      = payload['id'] as String;
    try {
      if (existing != null) {
        await DioClient.instance.patch(
          '/rim_additional_charges',
          queryParameters: {'id': 'eq.$id'},
          data: {...payload, 'updated_at': now, 'updated_by': session.userId}
            ..remove('id')..remove('client_id')..remove('company_id'),
          options: Options(headers: {'Prefer': 'return=minimal'}),
        );
      } else {
        await DioClient.instance.post(
          '/rim_additional_charges',
          data: {
            ...payload,
            'client_id':  session.clientId,
            'company_id': session.companyId,
            'is_deleted': false,
            'created_at': now,
            'created_by': session.userId,
          },
          options: Options(headers: {'Prefer': 'return=minimal'}),
        );
      }
      _load();
      return true;
    } catch (e, st) {
      AppLogger.error('AdditionalChargesSave', e, st);
      _showError(ErrorPresenter.format(e, action: 'save this charge type'));
      return false;
    }
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    try {
      await DioClient.instance.patch(
        '/rim_additional_charges',
        queryParameters: {'id': 'eq.${row['id']}'},
        data: {'is_deleted': true, 'updated_at': DateTime.now().toUtc().toIso8601String()},
        options: Options(headers: {'Prefer': 'return=minimal'}),
      );
      _load();
    } catch (e, st) {
      AppLogger.error('AdditionalChargesDelete', e, st);
      _showError(ErrorPresenter.format(e, action: 'delete this charge type'));
    }
  }

  Future<void> _confirmDelete(Map<String, dynamic> row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Charge Type?'),
        content: Text('Remove "${row['charge_name']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(false), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
              child: const Text('Delete', style: TextStyle(color: AppColors.negative))),
        ],
      ),
    );
    if (ok == true) _delete(row);
  }

  void _openDialog([Map<String, dynamic>? existing]) {
    if (Responsive.isMobile(context)) {
      _openTouch(existing);
      return;
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ChargeDialog(
        existing: existing,
        taxes: _taxes,
        onSave: (payload) => _save(payload, existing: existing),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Title/subtitle/Add-Charge button live in the shared TopBar via
    // ScreenHeaderMixin — not rendered here as body content.
    refreshScreenHeader();
    if (Responsive.isMobile(context)) return _ChargesPhone(this);
    final offline  = ref.watch(sessionProvider)?.offlineMode ?? false;
    final isMobile = Responsive.isMobile(context);
    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 16 : 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (offline) const OfflineBanner(),
              if (offline) const SizedBox(height: 16),

              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.negative.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.negative.withValues(alpha: 0.3)),
                  ),
                  child: Row(children: [
                    const Icon(Icons.error_outline, color: AppColors.negative, size: 18),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.negative))),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ]),
                ),
                const SizedBox(height: 20),
              ],

              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: _loading
                    ? const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
                    : _rows.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(40),
                            child: Center(
                              child: Column(children: [
                                Icon(Icons.receipt_long_outlined, size: 40, color: AppColors.textSecondary),
                                SizedBox(height: 12),
                                Text('No charge types yet.', style: TextStyle(color: AppColors.textSecondary)),
                                Text('Click "Add Charge" to create one.',
                                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              ]),
                            ),
                          )
                        : isMobile
                            ? Column(
                                children: _rows.map((r) => _buildMobileCard(r, offline)).toList(),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildTableHeader(),
                                  const Divider(height: 1),
                                  ..._rows.asMap().entries.map((e) => _buildRow(e.value, e.key.isEven)),
                                ],
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTableHeader() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: const BoxDecoration(
      color: AppColors.surfaceVariant,
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    child: const Row(children: [
      Expanded(flex: 2, child: _HCol('Code')),
      Expanded(flex: 3, child: _HCol('Name')),
      Expanded(flex: 2, child: _HCol('Applies To')),
      Expanded(flex: 2, child: _HCol('Nature')),
      Expanded(flex: 2, child: _HCol('Default', numeric: true)),
      Expanded(flex: 2, child: _HCol('Tax')),
      Expanded(flex: 2, child: _HCol('Active')),
      SizedBox(width: 90, child: _HCol('Actions')),
    ]),
  );

  Widget _buildRow(Map<String, dynamic> row, bool isEven) {
    final active  = row['is_active'] as bool? ?? true;
    final tax     = row['tax'] as Map<String, dynamic>?;
    final isPct   = row['amount_or_percent'] == 'PERCENT';
    final defVal  = isPct ? row['default_percent'] : row['default_amount'];
    final defText = defVal != null
        ? (isPct ? '${(defVal as num).toStringAsFixed(2)}%' : (defVal as num).toStringAsFixed(2))
        : '—';
    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    final tint = ThemePresetConfig.all[ref.watch(themePresetProvider)]!.primary;
    return Container(
      color: isEven ? Colors.transparent : AppColors.surfaceVariant.withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 2, child: Text(row['charge_code'] ?? '',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              overflow: TextOverflow.ellipsis)),
          Expanded(flex: 3, child: Text(row['charge_name'] ?? '',
              style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
              overflow: TextOverflow.ellipsis)),
          Expanded(flex: 2, child: Text(row['applicable_on'] ?? '',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              overflow: TextOverflow.ellipsis)),
          Expanded(flex: 2, child: Text(row['nature'] == 'DEDUCT' ? 'Deduct' : 'Add',
              style: TextStyle(fontSize: 12,
                  color: row['nature'] == 'DEDUCT' ? AppColors.negative : AppColors.positive))),
          Expanded(flex: 2, child: Text(defText, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
          Expanded(flex: 2, child: Text(
              (row['is_taxable'] as bool? ?? false) ? (tax?['tax_code'] as String? ?? '—') : 'Non-taxable',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              overflow: TextOverflow.ellipsis)),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (active ? AppColors.positive : AppColors.textDisabled).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(active ? 'Active' : 'Inactive',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                        color: active ? AppColors.positive : AppColors.textSecondary)),
              ),
            ),
          ),
          SizedBox(
            width: 90,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'Edit',
                icon: Icon(Icons.edit_outlined, size: 18, color: tint),
                onPressed: (canEdit && !offline) ? () => _openDialog(row) : null,
              ),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.negative),
                onPressed: (canEdit && !offline) ? () => _confirmDelete(row) : null,
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileCard(Map<String, dynamic> row, bool offline) {
    final active  = row['is_active'] as bool? ?? true;
    final tax     = row['tax'] as Map<String, dynamic>?;
    final tint    = ThemePresetConfig.all[ref.watch(themePresetProvider)]!.primary;
    final isPct   = row['amount_or_percent'] == 'PERCENT';
    final defVal  = isPct ? row['default_percent'] : row['default_amount'];
    final defText = defVal != null
        ? (isPct ? '${(defVal as num).toStringAsFixed(2)}%' : (defVal as num).toStringAsFixed(2))
        : '—';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${row['charge_code']}  ${row['charge_name']}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: (active ? AppColors.positive : AppColors.textDisabled).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(active ? 'Active' : 'Inactive',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                    color: active ? AppColors.positive : AppColors.textSecondary)),
          ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 16, runSpacing: 4, children: [
          Text('Applies: ${row['applicable_on'] ?? ''}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text(row['nature'] == 'DEDUCT' ? 'Deduct' : 'Add',
              style: TextStyle(fontSize: 12, color: row['nature'] == 'DEDUCT' ? AppColors.negative : AppColors.positive)),
          Text('Default: $defText', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text((row['is_taxable'] as bool? ?? false) ? (tax?['tax_code'] as String? ?? '—') : 'Non-taxable',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ]),
        const SizedBox(height: 4),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          IconButton(
            tooltip: 'Edit',
            icon: Icon(Icons.edit_outlined, size: 20, color: tint),
            onPressed: (canEdit && !offline) ? () => _openDialog(row) : null,
          ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.negative),
            onPressed: (canEdit && !offline) ? () => _confirmDelete(row) : null,
          ),
        ]),
      ]),
    );
  }
}

class _HCol extends StatelessWidget {
  final String text;
  final bool numeric;
  const _HCol(this.text, {this.numeric = false});
  @override
  Widget build(BuildContext context) => Text(text,
      textAlign: numeric ? TextAlign.right : TextAlign.left,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 0.3));
}

// ── Add / Edit Dialog ───────────────────────────────────────────────────────

class _ChargeDialog extends ConsumerStatefulWidget {
  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> taxes;
  final Future<bool> Function(Map<String, dynamic> payload) onSave;
  /// Shown inside a bottom sheet (phones): no dialog frame or title row.
  final bool sheet;
  final bool readOnly;
  const _ChargeDialog({this.existing, required this.taxes, required this.onSave, this.sheet = false, this.readOnly = false});

  @override
  ConsumerState<_ChargeDialog> createState() => _ChargeDialogState();
}

class _ChargeDialogState extends ConsumerState<_ChargeDialog> {
  final _formKey  = GlobalKey<FormState>();
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _sortCtrl = TextEditingController(text: '0');
  final _valueCtrl = TextEditingController();

  String  _applicableOn = 'BOTH';
  String  _nature       = 'ADD';
  String  _amountOrPercent = 'AMOUNT';
  bool    _isTaxable = false;
  String? _taxId;
  String? _glAccountId;
  bool    _isActive = true;
  bool    _saving   = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final d = widget.existing;
    if (d != null) {
      _codeCtrl.text   = d['charge_code'] ?? '';
      _nameCtrl.text   = d['charge_name'] ?? '';
      _sortCtrl.text   = (d['sort_order'] ?? 0).toString();
      _applicableOn    = d['applicable_on'] as String? ?? 'BOTH';
      _nature          = d['nature'] as String? ?? 'ADD';
      _amountOrPercent = d['amount_or_percent'] as String? ?? 'AMOUNT';
      _isTaxable       = d['is_taxable'] as bool? ?? false;
      _taxId           = d['tax_id'] as String?;
      _glAccountId     = d['default_gl_account_id'] as String?;
      _isActive        = d['is_active'] as bool? ?? true;
      final v = _amountOrPercent == 'PERCENT' ? d['default_percent'] : d['default_amount'];
      _valueCtrl.text  = v != null ? (v as num).toString() : '';
    }
  }

  @override
  void dispose() {
    _codeCtrl.dispose(); _nameCtrl.dispose(); _sortCtrl.dispose(); _valueCtrl.dispose();
    super.dispose();
  }

  // A sheet lives on the nearest navigator, a dialog on the root one.
  void _close([bool? saved]) => Navigator.of(context, rootNavigator: !widget.sheet).pop(saved);

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill in all required fields.'), backgroundColor: Colors.orange));
      return;
    }
    final raw = _valueCtrl.text.trim().replaceAll(',', '');
    final value = double.tryParse(raw);
    if (raw.isNotEmpty && value == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('The default ${_amountOrPercent == 'PERCENT' ? 'percent' : 'amount'} "${_valueCtrl.text.trim()}" is not a number.'),
          backgroundColor: Colors.orange));
      return;
    }
    setState(() => _saving = true);
    final saved = await widget.onSave({
      'id':                    widget.existing?['id'] as String? ?? const Uuid().v4(),
      'charge_code':           _codeCtrl.text.trim().toUpperCase(),
      'charge_name':           _nameCtrl.text.trim(),
      'applicable_on':         _applicableOn,
      'is_taxable':            _isTaxable,
      'tax_id':                _isTaxable ? _taxId : null,
      'nature':                _nature,
      'amount_or_percent':     _amountOrPercent,
      'default_percent':       _amountOrPercent == 'PERCENT' ? value : null,
      'default_amount':        _amountOrPercent == 'AMOUNT'  ? value : null,
      'default_gl_account_id': _glAccountId,
      'sort_order':            int.tryParse(_sortCtrl.text) ?? 0,
      'is_active':             _isActive,
    });
    if (!mounted) return;
    if (saved) {
      _close(true);
    } else {
      setState(() => _saving = false);
    }
  }

  /// A segmented choice; chips that wrap in a phone sheet, where the
  /// segmented bar would be wider than the screen at large text sizes.
  Widget _choice(Map<String, String> options, String value, ValueChanged<String> change) {
    if (widget.sheet) {
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in options.entries)
          ChoiceChip(label: Text(e.value), selected: value == e.key, onSelected: (_) => change(e.key)),
      ]);
    }
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [for (final e in options.entries) ButtonSegment(value: e.key, label: Text(e.value))],
      selected: {value},
      onSelectionChanged: (s) => change(s.first),
    );
  }

  String _displayAccount(Map<String, dynamic> a) => '[${a['account_code']}] ${a['account_name']}';

  // Account Picker convention app-wide: [code] name, search code OR name,
  // SakalAutocomplete (not a raw Autocomplete) for Up/Down/Enter keyboard
  // navigation -- same widget Sales Invoice's Customer picker uses.
  Widget _accountPicker(List<Map<String, dynamic>> accounts) {
    final matches  = accounts.where((a) => a['id'] == _glAccountId).toList();
    final selected = matches.isNotEmpty ? matches.first : null;
    return SakalAutocomplete<Map<String, dynamic>>(
      key: ValueKey(_glAccountId ?? 'none'),
      initialValue: TextEditingValue(text: selected != null ? _displayAccount(selected) : ''),
      displayStringForOption: _displayAccount,
      optionsBuilder: (v) {
        final q = v.text.toLowerCase().trim();
        if (q.isEmpty) return accounts.take(50);
        return accounts.where((a) =>
            (a['account_code'] as String? ?? '').toLowerCase().contains(q) ||
            (a['account_name']  as String? ?? '').toLowerCase().contains(q)).take(50);
      },
      onSelected: (a) => setState(() => _glAccountId = a['id'] as String?),
      decoration: const InputDecoration(labelText: 'Default GL Account', prefixIcon: Icon(Icons.account_balance_outlined)),
      style: const TextStyle(fontSize: 13),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);
    final tint = ThemePresetConfig.all[ref.watch(themePresetProvider)]!.primary;
    final isCompact = ref.watch(isCompactDensityProvider);
    final fieldStyle = SakalFieldCard.valueTextStyle(isCompact);
    final mobile = Responsive.isMobile(context);
    InputDecoration bare({String? hint}) => hint == null
        ? SakalFieldCard.bareDecoration
        : SakalFieldCard.bareDecoration.copyWith(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled, fontWeight: FontWeight.normal),
          );
    final form = IgnorePointer(
          ignoring: widget.readOnly,
          child: Form(
            key: _formKey,
            // The phone sheet already scrolls; a second scroll view inside it
            // keeps the actions below the visible area.
            child: SingleChildScrollView(
              physics: widget.sheet ? const NeverScrollableScrollPhysics() : null,
              primary: widget.sheet ? false : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!widget.sheet) ...[
                  Row(children: [
                    Icon(_isEdit ? Icons.edit_outlined : Icons.add_box_outlined, color: tint, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(_isEdit ? 'Edit Charge Type' : 'Add Charge Type',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: _close),
                  ]),
                  const SizedBox(height: 20),
                  ],

                  SakalFieldRow(isMobile: mobile, spans: const [4, 8], children: [
                    _isEdit
                        ? SakalFieldCard.readOnly(label: 'Code', value: _codeCtrl.text)
                        : SakalFieldCard(
                            label: 'Code',
                            required: true,
                            editable: true,
                            child: TextFormField(
                              controller: _codeCtrl,
                              textCapitalization: TextCapitalization.characters,
                              style: fieldStyle,
                              decoration: bare(),
                              validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                            ),
                          ),
                    SakalFieldCard(
                      label: 'Name',
                      required: true,
                      editable: true,
                      child: TextFormField(
                        controller: _nameCtrl,
                        style: fieldStyle,
                        decoration: bare(),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),

                  Text('Applies To', style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                  const SizedBox(height: 6),
                  _choice(const {'SALES': 'Sales', 'PURCHASE': 'Purchase', 'BOTH': 'Both'},
                      _applicableOn, (v) => setState(() => _applicableOn = v)),
                  const SizedBox(height: 14),

                  Text('Nature', style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                  const SizedBox(height: 6),
                  _choice(const {'ADD': 'Add to cost', 'DEDUCT': 'Deduct (rebate)'},
                      _nature, (v) => setState(() => _nature = v)),
                  const SizedBox(height: 14),

                  Row(children: [
                    SizedBox(
                      width: 150,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _amountOrPercent,
                        decoration: const InputDecoration(labelText: 'Default Type'),
                        items: const [
                          DropdownMenuItem(value: 'AMOUNT',  child: Text('Amount')),
                          DropdownMenuItem(value: 'PERCENT', child: Text('Percent')),
                        ],
                        onChanged: (v) => setState(() => _amountOrPercent = v!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: TextFormField(
                      controller: _valueCtrl,
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                          labelText: _amountOrPercent == 'PERCENT' ? 'Default %' : 'Default Amount'),
                    )),
                  ]),
                  const SizedBox(height: 6),
                  Text('Editable per transaction — only the type (Amount/Percent) is locked.',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                  const SizedBox(height: 14),

                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Taxable', style: TextStyle(fontSize: 14)),
                    subtitle: const Text('This charge itself attracts tax', style: TextStyle(fontSize: 11)),
                    value: _isTaxable,
                    onChanged: (v) => setState(() { _isTaxable = v; if (!v) _taxId = null; }),
                    activeThumbColor: AppColors.positive,
                  ),
                  if (_isTaxable) ...[
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _taxId,
                      decoration: const InputDecoration(labelText: 'Tax'),
                      items: widget.taxes.map((t) => DropdownMenuItem(
                        value: t['id'] as String,
                        child: Text('${t['tax_code']} — ${t['tax_name']}', style: const TextStyle(fontSize: 13)),
                      )).toList(),
                      onChanged: (v) => setState(() => _taxId = v),
                      validator: (v) => (_isTaxable && (v == null || v.isEmpty)) ? 'Select a tax' : null,
                    ),
                  ],
                  const SizedBox(height: 14),

                  accountsAsync.when(
                    data: (accounts) => _accountPicker(
                        accounts.where((a) => a['posting_allowed'] == true).toList()),
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                    error: (e, _) => Text('Could not load accounts: $e',
                        style: const TextStyle(fontSize: 12, color: AppColors.negative)),
                  ),
                  const SizedBox(height: 14),

                  Row(children: [
                    SizedBox(width: 100, child: TextFormField(
                      controller: _sortCtrl,
                      textAlign: TextAlign.right,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Sort Order'),
                    )),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Active', style: TextStyle(fontSize: 14)),
                        value: _isActive,
                        onChanged: (v) => setState(() => _isActive = v),
                        activeThumbColor: AppColors.positive,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 20),

                  if (!widget.sheet)
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                        onPressed: _saving ? null : _close,
                        child: const Text('Cancel')),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 140,
                      child: ElevatedButton(
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const SizedBox(height: 18, width: 18,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : Text(_isEdit ? 'Save Changes' : 'Add Charge'),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        );
    if (widget.sheet) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        form,
        MasterSheetActions(busy: _saving, canSave: !widget.readOnly, save: _save,
            label: _isEdit ? 'Save' : 'Add charge'),
      ]);
    }
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: form,
        ),
      ),
    );
  }
}
