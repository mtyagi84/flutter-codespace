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

/// One row per bank's own statement column layout. No repository/model
/// layer for this screen (direct DioClient calls), same convention as
/// sales_executive_master_screen.dart — small, self-contained master.
class BankStatementFormat {
  final String id;
  final String formatName;
  final String fileType; // CSV / EXCEL / PDF
  final int headerSkipRows;
  final Map<String, dynamic> columnMapping;
  final String dateFormat;
  final bool isActive;

  const BankStatementFormat({
    required this.id,
    required this.formatName,
    required this.fileType,
    required this.headerSkipRows,
    required this.columnMapping,
    required this.dateFormat,
    required this.isActive,
  });

  factory BankStatementFormat.fromJson(Map<String, dynamic> j) => BankStatementFormat(
        id:             j['id'] as String? ?? '',
        formatName:     j['format_name'] as String? ?? '',
        fileType:       j['file_type'] as String? ?? 'CSV',
        headerSkipRows: (j['header_skip_rows'] as num?)?.toInt() ?? 0,
        columnMapping:  (j['column_mapping'] as Map<String, dynamic>?) ?? const {},
        dateFormat:     j['date_format'] as String? ?? 'DD/MM/YYYY',
        isActive:       j['is_active'] as bool? ?? true,
      );
}

const _mappingKeys = <String, String>{
  'serial_no': 'Serial No (as printed, optional — helps count PDF columns correctly)',
  'txn_no': 'Transaction No',
  'txn_date': 'Transaction Date',
  'remarks': 'Remarks',
  'debit': 'Debit',
  'credit': 'Credit',
  'running_balance': 'Running Balance',
};

const _dateFormats = ['DD/MM/YYYY', 'DD-MM-YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD'];
const _fileTypes = ['CSV', 'EXCEL', 'PDF'];

/// Bank Statement Format Master (migration 174) — tells the Upload &
/// Review screen how to read a bank's own statement layout: which
/// row/column holds Transaction No/Date/Remarks/Debit/Credit/Running
/// Balance, how many header rows to skip, and the date format that bank
/// uses. Configured once per bank, reused on every upload. For CSV/EXCEL
/// each mapping value is the SOURCE COLUMN HEADER NAME as printed on the
/// statement; for PDF it's the column ORDER (1st, 2nd, 3rd…) since a PDF
/// has no reliable header text to key off.
class BankStatementFormatScreen extends ConsumerStatefulWidget {
  const BankStatementFormatScreen({super.key});

  @override
  ConsumerState<BankStatementFormatScreen> createState() => _BankStatementFormatScreenState();
}

class _BankStatementFormatScreenState extends ConsumerState<BankStatementFormatScreen>
    with ScreenPermissionMixin<BankStatementFormatScreen>, ScreenHeaderMixin<BankStatementFormatScreen> {
  @override String get screenName => RouteNames.bankStatementFormats;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
        title: 'Bank Statement Formats',
        mobileBackgroundColor: pine,
        actions: canAdd && !Responsive.isMobile(context)
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('New Format'),
                    onPressed: () => _showEntryDialog(),
                  ),
                ),
              ]
            : const [],
      );

  List<BankStatementFormat> _rows = [];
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
      final res = await DioClient.instance.get('/rim_bank_statement_formats', queryParameters: {
        'client_id': 'eq.${session.clientId}',
        'company_id': 'eq.${session.companyId}',
        'is_deleted': 'eq.false',
        'select': '*',
        'order': 'format_name.asc',
      });
      if (mounted) {
        setState(() {
          _rows = (res.data as List).map((j) => BankStatementFormat.fromJson(j as Map<String, dynamic>)).toList();
          _loading = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('BankStatementFormatsLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load bank statement formats'); });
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
        await DioClient.instance.post('/rim_bank_statement_formats', data: {...payload, 'created_by': session.userId});
      } else {
        await DioClient.instance.patch('/rim_bank_statement_formats',
            queryParameters: {'id': 'eq.$id'}, data: {...payload, 'updated_by': session.userId});
      }
      await _load();
      return null;
    } catch (e, st) {
      AppLogger.error('BankStatementFormatSave', e, st);
      return ErrorPresenter.format(e, action: 'save this format');
    }
  }

  Future<void> _toggleActive(BankStatementFormat row) async {
    if (Responsive.isMobile(context)) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                scrollable: true,
                title: Text(row.isActive ? 'Deactivate format?' : 'Activate format?'),
                content: Text(row.isActive
                    ? '${row.formatName} will no longer be offered for uploads.'
                    : '${row.formatName} will be offered for uploads again.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(row.isActive ? 'Deactivate' : 'Activate')),
                ],
              ));
      if (ok != true || !mounted) return;
    }
    final session = ref.read(sessionProvider)!;
    try {
      await DioClient.instance.patch('/rim_bank_statement_formats',
          queryParameters: {'id': 'eq.${row.id}'},
          data: {'is_active': !row.isActive, 'updated_by': session.userId});
      await _load();
    } catch (e, st) {
      AppLogger.error('BankStatementFormatToggle', e, st);
      _showError(ErrorPresenter.format(e, action: 'update this format'));
    }
  }

  Future<void> _showEntryDialog({BankStatementFormat? existing}) async {
    final session = ref.read(sessionProvider)!;
    await showFinanceEditor(
        context,
        existing == null ? 'New statement format' : 'Edit statement format',
        (_) => _FormatForm(
            existing: existing,
            phone: Responsive.isMobile(context),
            save: (payload) => _save(
                {'client_id': session.clientId, 'company_id': session.companyId, ...payload},
                id: existing?.id)));
  }

  Widget _buildRegister() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final rows = _rows.where((r) {
      if (_statusTab == 'ACTIVE' && !r.isActive) return false;
      if (_statusTab == 'INACTIVE' && r.isActive) return false;
      return q.isEmpty || r.formatName.toLowerCase().contains(q) || r.fileType.toLowerCase().contains(q);
    }).toList();
    return FinanceRegister<BankStatementFormat>(
      search: _searchCtrl,
      rows: rows,
      hint: 'Format name or file type',
      newLabel: 'New format',
      empty: 'No matching formats',
      statuses: const {null: 'All', 'ACTIVE': 'Active', 'INACTIVE': 'Inactive'},
      summary: '${rows.length} of ${_rows.length} formats',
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
      item: (r) => DocumentPanel(
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const DocumentMark(Icons.description_outlined),
              gap,
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                DocumentText(r.formatName, bold: true, size: DocumentUi.title),
                DocumentText('${r.fileType} · skip ${r.headerSkipRows} · ${r.dateFormat}', color: muted, size: DocumentUi.label),
              ])),
              r.isActive
                  ? const DocumentBadge('Active')
                  : const DocumentBadge('Inactive', bg: DocumentUi.amberBg, fg: DocumentUi.amber),
            ]),
            if (canEdit)
              Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: () => _toggleActive(r), child: Text(r.isActive ? 'Deactivate' : 'Activate'))),
          ]),
          tap: canEdit ? () => _showEntryDialog(existing: r) : null),
    );
  }

  @override
  Widget build(BuildContext context) {
    refreshScreenHeader();
    if (Responsive.isMobile(context)) return _buildRegister();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      child: SakalAdaptiveList<BankStatementFormat>(
        loading: _loading,
        error: _error,
        rows: _rows,
        columns: const [
          SakalListColumn('Format Name', flex: 3),
          SakalListColumn('File Type', flex: 2),
          SakalListColumn('Skip Rows', flex: 2),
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

  Widget _buildRow(BankStatementFormat r, int index) {
    return InkWell(
      onTap: canEdit ? () => _showEntryDialog(existing: r) : null,
      child: Container(
        color: index.isEven ? Colors.white : AppColors.background,
        child: Row(children: [
          Expanded(flex: 3, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Text(r.formatName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.primary)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(r.fileType, style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('${r.headerSkipRows}', style: const TextStyle(fontSize: 13)))),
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

  Widget _buildCard(BankStatementFormat r) {
    return InkWell(
      onTap: canEdit ? () => _showEntryDialog(existing: r) : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(r.formatName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary))),
            _statusBadge(r.isActive),
          ]),
          const SizedBox(height: 4),
          Text('${r.fileType} · skip ${r.headerSkipRows} header row(s)', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ]),
      ),
    );
  }

  Widget _emptyState() => const Center(
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(Icons.description_outlined, size: 48, color: AppColors.textDisabled),
      SizedBox(height: 16),
      Text('No bank statement formats found', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
      SizedBox(height: 8),
      Text('Define how each bank\'s statement is laid out before uploading one.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
    ]),
  );
}

class _FormatForm extends StatefulWidget {
  const _FormatForm({required this.existing, required this.phone, required this.save});
  final BankStatementFormat? existing;
  final bool phone;
  final Future<String?> Function(Map<String, dynamic>) save;
  @override
  State<_FormatForm> createState() => _FormatFormState();
}

class _FormatFormState extends State<_FormatForm> {
  late String fileType = widget.existing?.fileType ?? 'CSV';
  late String dateFormat = widget.existing?.dateFormat ?? 'DD/MM/YYYY';
  late final name = TextEditingController(text: widget.existing?.formatName ?? '');
  late final skip = TextEditingController(text: '${widget.existing?.headerSkipRows ?? 0}');
  late final mapping = {
    for (final k in _mappingKeys.keys)
      k: TextEditingController(text: widget.existing?.columnMapping[k]?.toString() ?? ''),
  };
  bool busy = false;
  String? problem;

  @override
  void dispose() {
    name.dispose();
    skip.dispose();
    for (final c in mapping.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final rows = int.tryParse(skip.text.trim().isEmpty ? '0' : skip.text.trim());
    if (name.text.trim().isEmpty) {
      setState(() => problem = 'Enter a format name.');
      return;
    }
    if (rows == null || rows < 0) {
      setState(() => problem = 'Header rows to skip must be a whole number.');
      return;
    }
    if (fileType == 'PDF' &&
        mapping.values.any((c) => c.text.trim().isNotEmpty && int.tryParse(c.text.trim()) == null)) {
      setState(() => problem = 'For PDF statements enter each column as its position: 1, 2, 3…');
      return;
    }
    setState(() {
      busy = true;
      problem = null;
    });
    final error = await widget.save({
      'format_name': name.text.trim(),
      'file_type': fileType,
      'header_skip_rows': rows,
      'date_format': dateFormat,
      'column_mapping': {
        for (final e in mapping.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
      },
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

  Future<void> _choose(String title, List<String> values, ValueChanged<String> set) async {
    final chosen = await DocumentPicker<String>(rows: values, title: title, label: (v) => v).pick(context);
    if (mounted && chosen != null) setState(() => set(chosen));
  }

  @override
  Widget build(BuildContext context) {
    final phone = widget.phone;
    Widget input(String label, TextEditingController c, {bool number = false}) => phone
        ? FinanceInput(label, c, number: number)
        : TextField(
            controller: c,
            keyboardType: number ? TextInputType.number : null,
            decoration: InputDecoration(labelText: label));
    Widget choice(String label, String value, List<String> values, ValueChanged<String> set) => phone
        ? FinanceField(label, value, tap: () => _choose(label, values, set))
        : DropdownButtonFormField<String>(
            initialValue: value,
            isExpanded: true, isDense: true, itemHeight: null,
            decoration: InputDecoration(labelText: label),
            items: values.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setState(() => set(v ?? value)));
    final gapBox = SizedBox(height: phone ? DocumentUi.sm : 10);
    return AbsorbPointer(
        absorbing: busy,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          input('Format Name * (e.g. HDFC Bank)', name),
          gapBox,
          choice('File Type *', fileType, _fileTypes, (v) => fileType = v),
          gapBox,
          input('Header Rows to Skip', skip, number: true),
          gapBox,
          choice('Date Format on Statement *', dateFormat, _dateFormats, (v) => dateFormat = v),
          const SizedBox(height: 14),
          Text(
            fileType == 'PDF'
                ? 'Column Mapping — enter the COLUMN ORDER (1, 2, 3…) as it appears in the PDF table:'
                : 'Column Mapping — enter the exact column HEADER NAME as printed on the statement:',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          for (final e in _mappingKeys.entries) ...[
            input(e.value, mapping[e.key]!, number: phone && fileType == 'PDF'),
            gapBox,
          ],
          FinanceEditorActions(busy: busy, problem: problem, save: _submit),
        ]));
  }
}
