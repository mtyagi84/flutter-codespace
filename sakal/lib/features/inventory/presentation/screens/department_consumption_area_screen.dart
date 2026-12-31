import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../domain/repositories/department_consumption_area_repository.dart';
import '../providers/department_consumption_area_providers.dart';

part 'department_consumption_area_phone.dart';

class _LinkRow {
  String? id; // null = not yet saved
  String? consumptionAreaId;
  String? accountId;
  String accountDisplay;
  bool deleted = false;

  _LinkRow({this.id, this.consumptionAreaId, this.accountId, this.accountDisplay = ''});
}

class DepartmentConsumptionAreaScreen extends ConsumerStatefulWidget {
  const DepartmentConsumptionAreaScreen({super.key});

  @override
  ConsumerState<DepartmentConsumptionAreaScreen> createState() => _DepartmentConsumptionAreaScreenState();
}

class _DepartmentConsumptionAreaScreenState extends ConsumerState<DepartmentConsumptionAreaScreen>
    with ScreenPermissionMixin<DepartmentConsumptionAreaScreen>, ScreenHeaderMixin<DepartmentConsumptionAreaScreen> {
  @override String get screenName => RouteNames.departmentConsumptionAreas;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final session = ref.read(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final canEdit = !isOffline && canAdd;
    final phone = Responsive.isMobile(context);
    return ScreenHeaderInfo(
      title: phone ? 'Consumption areas' : 'Consumption Area Setup',
      subtitle: phone ? session?.companyName : null,
      mobileBackgroundColor: pine,
      helpText: 'Link each Consumption Area to one Department and one expense account',
      actions: (canEdit && !_loading && !phone)
          ? [
              SakalHeaderActionButton(
                label: 'Save', icon: Icons.save_outlined, kind: SakalActionKind.save,
                loading: _saving, onPressed: _saving ? null : _saveAll,
              ),
            ]
          : const [],
    );
  }

  DepartmentConsumptionAreaRepository get _ds => ref.read(departmentConsumptionAreaRepositoryProvider);

  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _consumptionAreas = [];
  Set<String> _linkedAreaIds = {};
  String? _selectedDepartmentId;
  final List<_LinkRow> _rows = [];

  bool _loading = true;
  bool _loadingRows = false;
  bool _saving = false;
  String? _error;
  bool _dirty = false;
  int _rowsVersion = 0;
  int _departmentReset = 0; // remounts the desktop dropdown after a cancelled switch
  void _updateArea(VoidCallback update) => setState(update);

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final departments = await _ds.getDepartments(clientId: session.clientId, companyId: session.companyId);
      final areas        = await _ds.getConsumptionAreas(clientId: session.clientId, companyId: session.companyId);
      final linked        = await _ds.getAllLinkedAreaIds(clientId: session.clientId, companyId: session.companyId);
      if (!mounted) return;
      setState(() {
        _departments = departments;
        _consumptionAreas = areas;
        _linkedAreaIds = linked;
        _selectedDepartmentId = departments.isNotEmpty ? departments.first['id'] as String : null;
        _loading = false;
      });
      if (_selectedDepartmentId != null) await _loadRows();
    } catch (e, st) {
      AppLogger.error('DepartmentConsumptionAreaLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load consumption areas'); });
    }
  }

  Future<void> _loadRows() async {
    if (_selectedDepartmentId == null) return;
    final session = ref.read(sessionProvider)!;
    final version = ++_rowsVersion;
    setState(() { _loadingRows = true; _rows.clear(); _dirty = false; });
    try {
      final rows = await _ds.getLinksForDepartment(
        clientId: session.clientId, companyId: session.companyId, departmentId: _selectedDepartmentId!,
      );
      // A quicker switch to another department wins.
      if (!mounted || version != _rowsVersion) return;
      setState(() {
        _rows.addAll(rows.map((r) {
          final account = r['account'] as Map<String, dynamic>?;
          return _LinkRow(
            id: r['id'] as String,
            consumptionAreaId: r['consumption_area_id'] as String,
            accountId: r['account_id'] as String,
            accountDisplay: account != null ? '[${account['account_code']}] ${account['account_name']}' : '',
          );
        }));
        _loadingRows = false;
      });
    } catch (e, st) {
      AppLogger.error('DepartmentConsumptionAreaLoadLinks', e, st);
      if (mounted && version == _rowsVersion) { setState(() => _loadingRows = false); _showSnack(ErrorPresenter.format(e, action: 'load consumption area links'), color: AppColors.negative); }
    }
  }

  /// Switching department reloads its rows, so unsaved changes are
  /// confirmed first instead of being dropped without a word.
  Future<void> _onDepartmentChanged(String? id) async {
    if (id == null || id == _selectedDepartmentId || _saving) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Discard unsaved changes?'),
          content: const Text('The changes to this department have not been saved.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c, rootNavigator: true).pop(false), child: const Text('Keep editing')),
            FilledButton(onPressed: () => Navigator.of(c, rootNavigator: true).pop(true), child: const Text('Discard')),
          ],
        ),
      );
      if (discard != true || !mounted) {
        if (mounted) setState(() => _departmentReset++); // puts the dropdown back on the current department
        return;
      }
    }
    setState(() => _selectedDepartmentId = id);
    await _loadRows();
  }

  void _addRow() => setState(() { _rows.add(_LinkRow()); _dirty = true; });

  Future<void> _removeRow(_LinkRow row) async {
    if (_saving) return;
    if (row.id == null) {
      setState(() { _rows.remove(row); _dirty = true; });
      return;
    }
    final session = ref.read(sessionProvider)!;
    if (row.consumptionAreaId != null) {
      final blockReason = await _ds.canDeleteConsumptionArea(
        clientId: session.clientId, companyId: session.companyId, consumptionAreaId: row.consumptionAreaId!,
      );
      if (!mounted) return;
      if (blockReason != null) {
        _showSnack(blockReason, color: AppColors.negative);
        return;
      }
    }
    setState(() { row.deleted = true; _dirty = true; });
  }

  /// Areas not linked anywhere yet, and not already chosen on another row of
  /// this department — an area belongs to one department only.
  List<Map<String, dynamic>> _areaOptionsFor(_LinkRow row) {
    final takenHere = {
      for (final r in _rows)
        if (r != row && !r.deleted && r.consumptionAreaId != null) r.consumptionAreaId,
    };
    return _consumptionAreas
        .where((a) => (!_linkedAreaIds.contains(a['id']) || a['id'] == row.consumptionAreaId) &&
            !takenHere.contains(a['id']))
        .toList();
  }

  String _areaLabel(String? id) =>
      _consumptionAreas.where((a) => a['id'] == id).firstOrNull?['description'] as String? ?? '';

  String _departmentLabel(String? id) =>
      _departments.where((d) => d['id'] == id).firstOrNull?['description'] as String? ?? '';

  Future<void> _saveAll() async {
    if (_saving || (ref.read(sessionProvider)?.offlineMode ?? false)) return;
    final session = ref.read(sessionProvider)!;
    for (final row in _rows) {
      if (row.deleted) continue;
      if (row.consumptionAreaId == null || row.accountId == null) {
        _showSnack('Every row needs a Consumption Area and an Account.', color: AppColors.negative);
        return;
      }
    }

    setState(() { _saving = true; _error = null; });
    try {
      for (final row in _rows.where((r) => r.deleted && r.id != null)) {
        await _ds.deleteLink(id: row.id!, userId: session.userId);
      }
      for (final row in _rows.where((r) => !r.deleted)) {
        await _ds.saveLink(payload: {
          if (row.id != null) 'id': row.id,
          'client_id':           session.clientId,
          'company_id':          session.companyId,
          'department_id':       _selectedDepartmentId,
          'consumption_area_id': row.consumptionAreaId,
          'account_id':          row.accountId,
          'created_by':          session.userId,
          'updated_by':          session.userId,
        });
      }
      if (mounted) {
        _showSnack('Consumption areas saved.', color: AppColors.positive);
        setState(() => _saving = false);
      }
      await _reloadAfterSave(session);
    } catch (e, st) {
      AppLogger.error('DepartmentConsumptionAreaSave', e, st);
      if (!mounted) return;
      setState(() => _saving = false);
      _showSnack(ErrorPresenter.format(e, action: 'save the consumption areas'), color: AppColors.negative);
      // Some rows may already be saved; show what the server now holds.
      await _reloadAfterSave(session);
    }
  }

  Future<void> _reloadAfterSave(UserSession session) async {
    try {
      final linked = await _ds.getAllLinkedAreaIds(clientId: session.clientId, companyId: session.companyId);
      if (mounted) setState(() => _linkedAreaIds = linked);
      await _loadRows();
    } catch (e, st) {
      AppLogger.error('DepartmentConsumptionAreaReload', e, st);
    }
  }

  void _showSnack(String msg, {Color? color}) {
    if (!mounted) return;
    final phone = Responsive.isMobile(context);
    if (color == AppColors.negative && phone) {
      showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(title: 'Check consumption areas', message: msg));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (phone) messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: phone ? pine : color,
      behavior: phone ? SnackBarBehavior.floating : null,
      margin: phone ? const EdgeInsets.fromLTRB(
        DocumentUi.edge, DocumentUi.sm, DocumentUi.edge, DocumentUi.reviewHeight,
      ) : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final isMobile  = Responsive.isMobile(context);
    final canEdit   = !isOffline && canAdd;

    // Title/subtitle/Save button live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — not
    // rendered here as body content.
    refreshScreenHeader();
    // AppShell already owns the mobile offline banner.
    if (isMobile) return _AreaPhone(page: this, edit: canEdit, offline: isOffline);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOffline) const OfflineBanner(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : isOffline
                  ? const Center(child: Text('This screen needs a live connection.', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)))
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (_error != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: AppColors.negative.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.negative.withValues(alpha: 0.3)),
                            ),
                            child: Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.negative)),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (_departments.isEmpty)
                          const Text('No departments found — add "Department" values via Common Masters first.',
                              style: TextStyle(fontSize: 13, color: AppColors.textSecondary))
                        else ...[
                          SizedBox(
                            width: isMobile ? double.infinity : 320,
                            child: DropdownButtonFormField<String>(
                              decoration: const InputDecoration(labelText: 'Department', border: OutlineInputBorder(),
                                  isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                              isExpanded: true,
                              isDense: true,
                              itemHeight: null,
                              key: ValueKey('department-$_selectedDepartmentId-$_departmentReset'),
                              initialValue: _selectedDepartmentId,
                              items: _departments.map((d) => DropdownMenuItem(
                                  value: d['id'] as String,
                                  child: Text(d['description'] as String, overflow: TextOverflow.ellipsis))).toList(),
                              onChanged: _onDepartmentChanged,
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (_loadingRows)
                            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
                          else ...[
                            ..._rows.where((r) => !r.deleted).map((row) => _buildRow(row, canEdit)),
                            if (canEdit) Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: TextButton.icon(
                                onPressed: _addRow,
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Add Consumption Area'),
                              ),
                            ),
                          ],
                        ],
                      ]),
                    ),
        ),
      ],
    );
  }

  Widget _buildRow(_LinkRow row, bool canEdit) {
    const dec = InputDecoration(border: OutlineInputBorder(), isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10));
    final accountsAsync = ref.watch(accountsProvider);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        elevation: 0,
        color: AppColors.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                decoration: dec.copyWith(labelText: 'Consumption Area'),
                isExpanded: true,
                isDense: true,
                itemHeight: null,
                initialValue: row.consumptionAreaId,
                items: _areaOptionsFor(row).map((a) => DropdownMenuItem(
                    value: a['id'] as String,
                    child: Text(a['description'] as String, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))).toList(),
                onChanged: (!canEdit || row.id != null) ? null : (v) => setState(() { row.consumptionAreaId = v; _dirty = true; }),
              ),
            ),
            SizedBox(
              width: 280,
              child: accountsAsync.when(
                data: (accounts) => SakalAutocomplete<Map<String, dynamic>>(
                  key: ValueKey('${row.hashCode}-${row.accountDisplay}'),
                  initialValue: TextEditingValue(text: row.accountDisplay),
                  displayStringForOption: (a) => '[${a['account_code']}] ${a['account_name']}',
                  optionsBuilder: (v) {
                    if (!canEdit) return const [];
                    final q = v.text.toLowerCase().trim();
                    return q.isEmpty ? accounts : accounts.where((a) =>
                        (a['account_code'] as String? ?? '').toLowerCase().contains(q) ||
                        (a['account_name'] as String? ?? '').toLowerCase().contains(q));
                  },
                  onSelected: (a) => setState(() {
                    _dirty = true;
                    row.accountId = a['id'] as String;
                    row.accountDisplay = '[${a['account_code']}] ${a['account_name']}';
                  }),
                  enabled: canEdit,
                  decoration: dec.copyWith(labelText: 'Expense Account'),
                  style: const TextStyle(fontSize: 13),
                  optionBuilder: (context, a, isHighlighted) {
                    final parentRaw = a['parent'];
                    final parent = parentRaw is Map<String, dynamic> ? parentRaw : null;
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('[${a['account_code']}] ${a['account_name']}', style: const TextStyle(fontSize: 13)),
                      if (parent?['account_name'] != null)
                        Text(parent!['account_name'] as String, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                    ]);
                  },
                ),
                loading: () => const SizedBox(height: 48, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
                error: (e, _) => Text(ErrorPresenter.format(e, action: 'load accounts'),
                    style: const TextStyle(fontSize: 12, color: AppColors.negative)),
              ),
            ),
            if (canEdit) IconButton(
              icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.negative),
              onPressed: () => _removeRow(row),
            ),
          ]),
        ),
      ),
    );
  }
}
