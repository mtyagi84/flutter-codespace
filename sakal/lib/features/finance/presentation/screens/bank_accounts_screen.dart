import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/sakal_adaptive_list.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../widgets/finance_touch.dart';

/// One row per Bank-nature rim_accounts row set up for reconciliation. No
/// repository/model layer for this screen, same convention as
/// sales_executive_master_screen.dart.
class BankAccount {
  final String id;
  final String accountId;
  final String accountCode;
  final String accountName;
  final String bankName;
  final String? accountNumber;
  final String? branchName;
  final String? ifscSwiftCode;
  final String? defaultFormatId;
  final String? defaultFormatName;
  final bool isActive;

  const BankAccount({
    required this.id,
    required this.accountId,
    required this.accountCode,
    required this.accountName,
    required this.bankName,
    required this.accountNumber,
    required this.branchName,
    required this.ifscSwiftCode,
    required this.defaultFormatId,
    required this.defaultFormatName,
    required this.isActive,
  });

  factory BankAccount.fromJson(Map<String, dynamic> j) {
    final account = j['account'] as Map<String, dynamic>?;
    final format = j['default_format'] as Map<String, dynamic>?;
    return BankAccount(
      id:                j['id'] as String? ?? '',
      accountId:         j['account_id'] as String? ?? '',
      accountCode:       account?['account_code'] as String? ?? '',
      accountName:       account?['account_name'] as String? ?? '',
      bankName:          j['bank_name'] as String? ?? '',
      accountNumber:     j['account_number'] as String?,
      branchName:        j['branch_name'] as String?,
      ifscSwiftCode:     j['ifsc_swift_code'] as String?,
      defaultFormatId:   j['default_format_id'] as String?,
      defaultFormatName: format?['format_name'] as String?,
      isActive:          j['is_active'] as bool? ?? true,
    );
  }
}

/// Bank Accounts (migration 174) — links a Bank-nature rim_accounts row to
/// its real bank details (bank name/account number/branch/IFSC-SWIFT) and
/// a default Bank Statement Format, so the Upload & Review screen knows
/// which account this is and can pre-select its parsing format.
class BankAccountsScreen extends ConsumerStatefulWidget {
  const BankAccountsScreen({super.key});

  @override
  ConsumerState<BankAccountsScreen> createState() => _BankAccountsScreenState();
}

class _BankAccountsScreenState extends ConsumerState<BankAccountsScreen>
    with ScreenPermissionMixin<BankAccountsScreen>, ScreenHeaderMixin<BankAccountsScreen> {
  @override String get screenName => RouteNames.bankAccounts;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
        title: 'Bank Accounts',
        mobileBackgroundColor: pine,
        actions: canAdd && !Responsive.isMobile(context)
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('New Bank Account'),
                    onPressed: () => _showEntryDialog(),
                  ),
                ),
              ]
            : const [],
      );

  List<BankAccount> _rows = [];
  List<Map<String, dynamic>> _bankNatureAccounts = [];
  List<Map<String, dynamic>> _formats = [];
  bool _loading = true;
  String? _error;
  final _searchCtrl = TextEditingController();
  String? _statusTab;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        DioClient.instance.get('/rim_bank_accounts', queryParameters: {
          'client_id': 'eq.${session.clientId}',
          'company_id': 'eq.${session.companyId}',
          'is_deleted': 'eq.false',
          'select': '*,account:rim_accounts!account_id(account_code,account_name),'
              'default_format:rim_bank_statement_formats!default_format_id(format_name)',
          'order': 'bank_name.asc',
        }),
        DioClient.instance.get('/rim_accounts', queryParameters: {
          'client_id': 'eq.${session.clientId}',
          'company_id': 'eq.${session.companyId}',
          'account_nature': 'eq.Bank',
          'posting_allowed': 'eq.true',
          'is_deleted': 'eq.false',
          'select': 'id,account_code,account_name',
          'order': 'account_name.asc',
        }),
        DioClient.instance.get('/rim_bank_statement_formats', queryParameters: {
          'client_id': 'eq.${session.clientId}',
          'company_id': 'eq.${session.companyId}',
          'is_active': 'eq.true', 'is_deleted': 'eq.false',
          'select': 'id,format_name',
          'order': 'format_name.asc',
        }),
      ]);
      if (mounted) {
        setState(() {
          _rows = (results[0].data as List).map((j) => BankAccount.fromJson(j as Map<String, dynamic>)).toList();
          _bankNatureAccounts = List<Map<String, dynamic>>.from(results[1].data as List);
          _formats = List<Map<String, dynamic>>.from(results[2].data as List);
          _loading = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('BankAccountsLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load bank accounts'); });
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: AppColors.negative));
  }

  /// Returns a message when the save failed, so the editor stays open.
  Future<String?> _save(Map<String, dynamic> payload, {String? id}) async {
    final session = ref.read(sessionProvider)!;
    try {
      if (id == null) {
        await DioClient.instance.post('/rim_bank_accounts', data: {...payload, 'created_by': session.userId});
      } else {
        await DioClient.instance.patch('/rim_bank_accounts',
            queryParameters: {'id': 'eq.$id'}, data: {...payload, 'updated_by': session.userId});
      }
      await _load();
      return null;
    } catch (e, st) {
      AppLogger.error('BankAccountsSave', e, st);
      return ErrorPresenter.format(e, action: 'save this bank account');
    }
  }

  Future<void> _toggleActive(BankAccount row) async {
    if (Responsive.isMobile(context)) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                scrollable: true,
                title: Text(row.isActive ? 'Deactivate bank account?' : 'Activate bank account?'),
                content: Text(row.isActive
                    ? '${row.bankName} will no longer be offered for new statements.'
                    : '${row.bankName} will be offered for new statements again.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(row.isActive ? 'Deactivate' : 'Activate')),
                ],
              ));
      if (ok != true || !mounted) return;
    }
    final session = ref.read(sessionProvider)!;
    try {
      await DioClient.instance.patch('/rim_bank_accounts',
          queryParameters: {'id': 'eq.${row.id}'},
          data: {'is_active': !row.isActive, 'updated_by': session.userId});
      await _load();
    } catch (e, st) {
      AppLogger.error('BankAccountsToggle', e, st);
      _showError(ErrorPresenter.format(e, action: 'update this bank account'));
    }
  }

  Future<void> _showEntryDialog({BankAccount? existing}) async {
    final session = ref.read(sessionProvider)!;
    await showFinanceEditor(
        context,
        existing == null ? 'New bank account' : 'Edit bank account',
        (_) => _BankAccountForm(
            existing: existing,
            accounts: _bankNatureAccounts,
            formats: _formats,
            phone: Responsive.isMobile(context),
            save: (payload) => _save(
                {'client_id': session.clientId, 'company_id': session.companyId, ...payload},
                id: existing?.id)));
  }

  List<BankAccount> get _visible {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _rows.where((r) {
      if (_statusTab == 'ACTIVE' && !r.isActive) return false;
      if (_statusTab == 'INACTIVE' && r.isActive) return false;
      return q.isEmpty ||
          [r.bankName, r.accountCode, r.accountName, r.accountNumber ?? '']
              .any((v) => v.toLowerCase().contains(q));
    }).toList();
  }

  Widget _buildRegister() {
    final rows = _visible;
    return FinanceRegister<BankAccount>(
      search: _searchCtrl,
      rows: rows,
      hint: 'Bank, ledger or account number',
      newLabel: 'New bank account',
      empty: 'No matching bank accounts',
      statuses: const {null: 'All', 'ACTIVE': 'Active', 'INACTIVE': 'Inactive'},
      summary: '${rows.length} of ${_rows.length} accounts',
      status: _statusTab,
      onStatus: (s) => setState(() => _statusTab = s),
      reset: () {
        _searchCtrl.clear();
        setState(() => _statusTab = null);
      },
      loading: _loading,
      error: _error,
      refresh: _load,
      create: canAdd ? () => _showEntryDialog() : null,
      item: (r) => _BankAccountCard(r,
          edit: canEdit ? () => _showEntryDialog(existing: r) : null,
          toggle: canEdit ? () => _toggleActive(r) : null),
    );
  }

  @override
  Widget build(BuildContext context) {
    refreshScreenHeader();
    if (Responsive.isMobile(context)) return _buildRegister();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      child: SakalAdaptiveList<BankAccount>(
        loading: _loading,
        error: _error,
        rows: _rows,
        columns: const [
          SakalListColumn('Ledger Account', flex: 3),
          SakalListColumn('Bank Name', flex: 3),
          SakalListColumn('Account Number', flex: 2),
          SakalListColumn('Default Format', flex: 2),
          SakalListColumn('Status', flex: 2),
          SakalListColumn('', flex: 2),
        ],
        rowBuilder: _buildRow,
        cardBuilder: _buildCard,
        emptyState: _emptyState(),
      ),
    );
  }

  Widget _statusBadge(bool isActive) {
    final color = isActive ? AppColors.positive : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4), border: Border.all(color: color.withValues(alpha: 0.4))),
      child: Text(isActive ? 'Active' : 'Inactive', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _buildRow(BankAccount r, int index) {
    return InkWell(
      onTap: canEdit ? () => _showEntryDialog(existing: r) : null,
      child: Container(
        color: index.isEven ? Colors.white : AppColors.background,
        child: Row(children: [
          Expanded(flex: 3, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Text('[${r.accountCode}] ${r.accountName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.primary)))),
          Expanded(flex: 3, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(r.bankName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(r.accountNumber ?? '—', style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(r.defaultFormatName ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _statusBadge(r.isActive))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(alignment: WrapAlignment.start, spacing: 0, runSpacing: 0, children: [
                if (canEdit) IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _showEntryDialog(existing: r), tooltip: 'Edit'),
                if (canEdit) IconButton(
                    icon: Icon(r.isActive ? Icons.block : Icons.check_circle_outline, size: 16, color: r.isActive ? AppColors.negative : AppColors.positive),
                    padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _toggleActive(r), tooltip: r.isActive ? 'Deactivate' : 'Activate'),
              ]))),
        ]),
      ),
    );
  }

  Widget _buildCard(BankAccount r) {
    return InkWell(
      onTap: canEdit ? () => _showEntryDialog(existing: r) : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(r.bankName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary))),
            _statusBadge(r.isActive),
          ]),
          const SizedBox(height: 4),
          Text('[${r.accountCode}] ${r.accountName}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          if (r.accountNumber != null) ...[
            const SizedBox(height: 4),
            Text('A/c: ${r.accountNumber}', style: const TextStyle(fontSize: 12)),
          ],
        ]),
      ),
    );
  }

  Widget _emptyState() => const Center(
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(Icons.account_balance_outlined, size: 48, color: AppColors.textDisabled),
      SizedBox(height: 16),
      Text('No bank accounts found', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
      SizedBox(height: 8),
      Text('Link a Bank ledger account to its real bank details to enable reconciliation.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
    ]),
  );
}

class _BankAccountCard extends StatelessWidget {
  const _BankAccountCard(this.row, {required this.edit, required this.toggle});
  final BankAccount row;
  final VoidCallback? edit, toggle;
  @override
  Widget build(BuildContext context) => DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const DocumentMark(Icons.account_balance_outlined),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(row.bankName, bold: true, size: DocumentUi.title),
            DocumentText('[${row.accountCode}] ${row.accountName}', color: muted, size: DocumentUi.label, lines: 2),
          ])),
          row.isActive
              ? const DocumentBadge('Active')
              : const DocumentBadge('Inactive', bg: DocumentUi.amberBg, fg: DocumentUi.amber),
        ]),
        const SizedBox(height: DocumentUi.sm),
        DocumentText(
            [if (row.accountNumber != null) 'A/c ${row.accountNumber}', 'Format ${row.defaultFormatName ?? 'chosen on upload'}']
                .join(' · '),
            size: DocumentUi.label),
        if (toggle != null)
          Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: toggle, child: Text(row.isActive ? 'Deactivate' : 'Activate'))),
      ]),
      tap: edit);
}

class _BankAccountForm extends StatefulWidget {
  const _BankAccountForm(
      {required this.existing, required this.accounts, required this.formats, required this.phone, required this.save});
  final BankAccount? existing;
  final List<Map<String, dynamic>> accounts, formats;
  final bool phone;
  final Future<String?> Function(Map<String, dynamic>) save;
  @override
  State<_BankAccountForm> createState() => _BankAccountFormState();
}

class _BankAccountFormState extends State<_BankAccountForm> {
  late String? accountId = widget.existing?.accountId;
  late String? formatId = widget.existing?.defaultFormatId;
  late final bankName = TextEditingController(text: widget.existing?.bankName ?? '');
  late final number = TextEditingController(text: widget.existing?.accountNumber ?? '');
  late final branch = TextEditingController(text: widget.existing?.branchName ?? '');
  late final swift = TextEditingController(text: widget.existing?.ifscSwiftCode ?? '');
  bool busy = false;
  String? problem;

  @override
  void dispose() {
    for (final c in [bankName, number, branch, swift]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _account(Map<String, dynamic> a) => '[${a['account_code']}] ${a['account_name']}';
  String? get _accountLabel {
    final a = widget.accounts.where((a) => a['id'] == accountId).firstOrNull;
    if (a != null) return _account(a);
    final e = widget.existing;
    return e == null ? null : '[${e.accountCode}] ${e.accountName}';
  }

  String? get _formatLabel => widget.formats.where((f) => f['id'] == formatId).firstOrNull?['format_name'] as String?;

  Future<void> _submit() async {
    if (accountId == null || bankName.text.trim().isEmpty) {
      setState(() => problem = 'Select a bank ledger account and enter the bank name.');
      return;
    }
    setState(() {
      busy = true;
      problem = null;
    });
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final error = await widget.save({
      'account_id': accountId,
      'bank_name': bankName.text.trim(),
      'account_number': opt(number),
      'branch_name': opt(branch),
      'ifsc_swift_code': opt(swift),
      'default_format_id': formatId,
    });
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        busy = false;
        problem = error;
      });
    }
  }

  Future<void> _pickAccount() async {
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: widget.accounts, title: 'Bank ledger account', label: _account)
        .pick(context);
    if (mounted && chosen != null) setState(() => accountId = chosen['id'] as String);
  }

  Future<void> _pickFormat() async {
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: [const {'id': ''}, ...widget.formats],
            title: 'Default statement format',
            label: (f) => f['id'] == '' ? 'Choose on upload' : f['format_name'] as String? ?? '')
        .pick(context);
    if (mounted && chosen != null) setState(() => formatId = chosen['id'] == '' ? null : chosen['id'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    Widget input(String label, TextEditingController c) => widget.phone
        ? FinanceInput(label, c)
        : TextField(controller: c, decoration: InputDecoration(labelText: label));
    final gapBox = SizedBox(height: widget.phone ? DocumentUi.sm : 10);
    return AbsorbPointer(
        absorbing: busy,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.phone)
            FinanceField('Bank ledger account *', _accountLabel,
                placeholder: 'Search by name or code', icon: Icons.search, tap: editing ? null : _pickAccount)
          else
            DropdownButtonFormField<String?>(
              initialValue: accountId,
              isExpanded: true, isDense: true, itemHeight: null,
              decoration: const InputDecoration(labelText: 'Chart of Accounts — Bank Ledger *'),
              items: widget.accounts
                  .map((a) => DropdownMenuItem(value: a['id'] as String, child: Text(_account(a), overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: editing ? null : (v) => setState(() => accountId = v),
            ),
          gapBox,
          input('Bank Name *', bankName),
          gapBox,
          input('Account Number', number),
          gapBox,
          input('Branch', branch),
          gapBox,
          input('IFSC / SWIFT Code', swift),
          gapBox,
          if (widget.phone)
            FinanceField('Default statement format', _formatLabel ?? 'Choose on upload', tap: _pickFormat)
          else
            DropdownButtonFormField<String?>(
              initialValue: formatId,
              isExpanded: true, isDense: true, itemHeight: null,
              decoration: const InputDecoration(labelText: 'Default Statement Format'),
              items: [
                const DropdownMenuItem(value: null, child: Text('— Choose on upload —')),
                ...widget.formats.map((f) => DropdownMenuItem(value: f['id'] as String, child: Text(f['format_name'] as String, overflow: TextOverflow.ellipsis))),
              ],
              onChanged: (v) => setState(() => formatId = v),
            ),
          FinanceEditorActions(busy: busy, problem: problem, save: _submit),
        ]));
  }
}
