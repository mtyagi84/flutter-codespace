import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/master_touch.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../data/datasources/tax_master_remote_ds.dart';
import '../../data/models/tax_group_member_model.dart';
import '../../data/models/tax_group_model.dart';
import '../../data/models/tax_model.dart';

part 'tax_groups_phone.dart';

class TaxGroupsScreen extends ConsumerStatefulWidget {
  const TaxGroupsScreen({super.key});
  @override
  ConsumerState<TaxGroupsScreen> createState() => _TaxGroupsScreenState();
}

class _TaxGroupsScreenState extends ConsumerState<TaxGroupsScreen>
    with ScreenPermissionMixin<TaxGroupsScreen>, ScreenHeaderMixin<TaxGroupsScreen> {
  @override String get screenName => '/master/tax-groups';

  // Same two-panel master/detail shape as Chart of Accounts / Customers /
  // Suppliers — no page-level title of its own, just panel-internal
  // headers ("Tax Groups" list header, "New/Edit Tax Group" form header).
  // A plain static title here is still better than TopBar's blank fallback.
  @override
  ScreenHeaderInfo buildScreenHeader() => Responsive.isMobile(context)
      ? ScreenHeaderInfo(
          title: _panelMode == 'add'
              ? 'New tax group'
              : _panelMode == 'edit'
                  ? (_editing?.groupName ?? 'Tax group')
                  : 'Tax groups',
          subtitle: _panelMode == 'none' ? '${_groups.length} groups' : _editing?.groupCode,
          mobileBackgroundColor: pine)
      : const ScreenHeaderInfo(title: 'Tax Groups');

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  // Members of the open group as loaded; null while loading or after a
  // failed load, when saving must not touch the members.
  List<TaxGroupMemberModel>? _loadedMembers;
  String? _membersError;
  bool _dirty = false;
  // Code of a new group already inserted this session, so a retry after a
  // later step failed does not insert it again.
  String? _createdCode;
  final _searchCtrl = TextEditingController();
  void _updatePhone(VoidCallback update) => setState(update);

  List<TaxGroupModel>  _groups  = [];
  List<TaxModel>       _allTaxes = [];
  bool    _loading = true;
  bool    _saving  = false;
  String? _error;
  String  _search  = '';

  String          _panelMode = 'none';
  TaxGroupModel?  _editing;
  // Members for the group being edited
  List<TaxGroupMemberModel> _members = [];

  // Form
  final _formKey   = GlobalKey<FormState>();
  final _codeCtrl  = TextEditingController();
  final _nameCtrl  = TextEditingController();
  final _descCtrl  = TextEditingController();
  final _sortCtrl  = TextEditingController();
  String _selApplicable = 'BOTH';
  bool   _formActive    = true;

  late TaxMasterRemoteDs _ds;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      if (mounted) setState(() => _search = _searchCtrl.text.trim().toLowerCase());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ds = TaxMasterRemoteDs();
      _load();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _codeCtrl.dispose(); _nameCtrl.dispose();
    _descCtrl.dispose(); _sortCtrl.dispose();
    super.dispose();
  }

  bool get _canAdd  => canAdd;
  bool get _canEdit => canEdit;

  // ── Load ────────────────────────────────────────────────────────────────────

  Future<void> _load() async {
    final s = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _ds.getTaxGroups(clientId: s.clientId, companyId: s.companyId),
        _ds.getTaxes(clientId: s.clientId, companyId: s.companyId),
      ]);
      _groups   = results[0] as List<TaxGroupModel>;
      _allTaxes = results[1] as List<TaxModel>;
    } catch (e, st) {
      AppLogger.error('TaxGroupsLoad', e, st);
      if (mounted) setState(() => _error = ErrorPresenter.format(e, action: 'load the tax groups'));
    } finally {
      if (mounted) setState(() => _loading = false);
      logPermissions();
    }
  }

  TaxModel? _taxById(String id) =>
      _allTaxes.firstWhere((t) => t.id == id, orElse: () =>
          TaxModel(id: id, clientId: '', companyId: '', taxCode: '?', taxName: '?', taxTypeCode: 'VAT'));

  // ── Panel ────────────────────────────────────────────────────────────────────

  void _openAdd() {
    _editing      = null;
    _members      = [];
    _loadedMembers = const [];
    _membersError = null;
    _dirty        = false;
    _createdCode  = null;
    _codeCtrl.clear();
    _nameCtrl.clear();
    _descCtrl.clear();
    _sortCtrl.text  = '0';
    _selApplicable  = 'BOTH';
    _formActive     = true;
    setState(() => _panelMode = 'add');
  }

  Future<void> _openEdit(TaxGroupModel group) async {
    _editing      = group;
    _codeCtrl.text  = group.groupCode;
    _nameCtrl.text  = group.groupName;
    _descCtrl.text  = group.description ?? '';
    _sortCtrl.text  = group.sortOrder.toString();
    _selApplicable  = group.applicableOn;
    _formActive     = group.isActive;
    setState(() { _panelMode = 'edit'; _members = []; _loadedMembers = null; _membersError = null; _dirty = false; });
    await _loadMembers(group);
  }

  Future<void> _loadMembers(TaxGroupModel group) async {
    if (group.id == null) return;
    setState(() { _membersError = null; _loadedMembers = null; });
    try {
      final raw = await _ds.getMembersForGroup(group.id!);
      // Another group may have been opened while these loaded.
      if (!mounted || _editing?.id != group.id) return;
      // Resolve display names from loaded taxes
      final members = raw.map((m) {
        final t = _taxById(m.taxId);
        return m.withDisplay(code: t?.taxCode ?? '?', name: t?.taxName ?? '?');
      }).toList();
      setState(() { _members = [...members]; _loadedMembers = members; });
    } catch (e, st) {
      AppLogger.error('TaxGroupsMembers', e, st);
      if (mounted && _editing?.id == group.id) {
        setState(() => _membersError = ErrorPresenter.format(e, action: 'load this group\'s taxes'));
      }
    }
  }

  void _closePanel() => setState(() => _panelMode = 'none');

  // ── Save ─────────────────────────────────────────────────────────────────────

  String? _phoneProblem() {
    if (_codeCtrl.text.trim().isEmpty) return 'Enter a group code.';
    if (_nameCtrl.text.trim().isEmpty) return 'Enter a group name.';
    return null;
  }

  void _showProblem(String message) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      showMasterProblem(context, 'Check tax group', message);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: AppColors.negative));
    }
  }

  Future<void> _saveGroup() async {
    if (_saving) return;
    final form = _formKey.currentState;
    if (form != null) {
      if (!form.validate()) return;
    } else {
      final problem = _phoneProblem();
      if (problem != null) {
        _showProblem(problem);
        return;
      }
    }
    if (_loadedMembers == null) {
      _showProblem(_membersError ?? 'This group\'s taxes are still loading. Try again in a moment.');
      return;
    }
    final s = ref.read(sessionProvider)!;
    setState(() => _saving = true);
    try {
      final isEdit = _editing != null;
      final payload = {
        if (isEdit) 'id': _editing!.id,
        'client_id':    s.clientId,
        'company_id':   s.companyId,
        'group_code':   _codeCtrl.text.trim().toUpperCase(),
        'group_name':   _nameCtrl.text.trim(),
        'applicable_on': _selApplicable,
        if (_descCtrl.text.trim().isNotEmpty) 'description': _descCtrl.text.trim(),
        'sort_order':   int.tryParse(_sortCtrl.text) ?? 0,
        'is_active':    _formActive,
        'is_deleted':   false,
        'updated_by':   s.userId,
        'updated_at':   DateTime.now().toIso8601String(),
        if (!isEdit) 'created_by': s.userId,
      };
      final code = _codeCtrl.text.trim().toUpperCase();
      if (isEdit || _createdCode != code) {
        await _ds.saveTaxGroup(payload);
        if (!isEdit) _createdCode = code;
      }

      // For edit: save updated members via atomic RPC.
      // For add: we need the new group ID first — reload and find by code.
      String? groupId = _editing?.id;
      if (!isEdit) {
        final freshGroups = await _ds.getTaxGroups(clientId: s.clientId, companyId: s.companyId);
        // Never fall back to another group: its members would be replaced.
        final saved = freshGroups
            .where((g) => g.groupCode == _codeCtrl.text.trim().toUpperCase())
            .firstOrNull;
        if (saved == null) {
          throw StateError('The new tax group was saved but could not be found again. '
              'Reopen it from the list to add its taxes.');
        }
        groupId = saved.id;
        // A retry after a failed member save now updates this group.
        _editing = saved;
      }
      // An edit always sends the list, so removing every tax really removes them.
      if (groupId != null && (isEdit || _members.isNotEmpty)) {
        await _ds.replaceGroupMembers(
          groupId:   groupId,
          clientId:  s.clientId,
          companyId: s.companyId,
          members:   _members,
          userId:    s.userId,
        );
      }
      final savedName = _nameCtrl.text.trim();
      _dirty = false;
      _closePanel();
      await _load();
      if (mounted && Responsive.isMobile(context)) showMasterSaved(context, '$savedName saved.');
    } catch (e, st) {
      AppLogger.error('TaxGroupsSave', e, st);
      _showProblem(e is StateError ? e.message : ErrorPresenter.format(e, action: 'save this tax group'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteGroup(TaxGroupModel group) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Tax Group?'),
        content: Text('Delete "${group.groupCode} — ${group.groupName}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.negative),
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final s = ref.read(sessionProvider)!;
    try {
      await _ds.softDeleteTaxGroup(id: group.id!, userId: s.userId);
    } catch (e, st) {
      AppLogger.error('TaxGroupsDelete', e, st);
      _showProblem(ErrorPresenter.format(e, action: 'delete this tax group'));
      return;
    }
    if (_panelMode == 'edit' && _editing?.id == group.id) _closePanel();
    await _load();
  }

  // ── Members management ────────────────────────────────────────────────────────

  void _removeMember(int index) {
    setState(() {
      _members.removeAt(index);
      _renumber();
    });
  }

  void _renumber() {
    for (int i = 0; i < _members.length; i++) {
      _members[i] = _members[i].copyWith(sequenceNo: i + 1);
    }
  }

  Future<void> _showAddMemberSheet() async {
    final alreadyIds = _members.map((m) => m.taxId).toSet();
    final available  = _allTaxes
        .where((t) => t.id != null && !alreadyIds.contains(t.id) && t.isActive)
        .toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No taxes available to add.')));
      return;
    }
    String filter = '';
    final selected = await showModalBottomSheet<TaxModel>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setS) => SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.6,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Search taxes…', isDense: true,
                    prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setS(() => filter = v.toLowerCase()),
              ),
            ),
            Expanded(
              child: ListView(
                children: available
                    .where((t) => filter.isEmpty
                        || t.taxCode.toLowerCase().contains(filter)
                        || t.taxName.toLowerCase().contains(filter))
                    .map((t) => ListTile(
                          dense: true,
                          title: Text('[${t.taxCode}] ${t.taxName}',
                              style: const TextStyle(fontSize: 13)),
                          subtitle: Text(t.taxTypeCode,
                              style: const TextStyle(fontSize: 11)),
                          onTap: () => Navigator.pop(ctx, t),
                        ))
                    .toList(),
              ),
            ),
          ]),
        ),
      ),
    );
    if (selected == null || selected.id == null) return;
    final s = ref.read(sessionProvider)!;
    setState(() {
      _members.add(TaxGroupMemberModel(
        clientId:   s.clientId,
        companyId:  s.companyId,
        taxGroupId: _editing?.id ?? '',
        taxId:      selected.id!,
        sequenceNo: _members.length + 1,
        taxCode:    selected.taxCode,
        taxName:    selected.taxName,
      ));
    });
  }

  // ── Build ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final showPanel = _panelMode != 'none';
    refreshScreenHeader();
    if (Responsive.isMobile(context)) return _TaxGroupsPhone(this);

    // Same isMobile-only split-panel convention as the converted Customer/
    // Supplier Master screens — AppShell already supplies Scaffold/TopBar/
    // OfflineBanner, so this screen only ever returns its own content.
    if (Responsive.isMobile(context)) {
      if (showPanel) return _formPanel();
      return _listPanel();
    }

    return Row(children: [
      SizedBox(width: 440, child: _listPanel()),
      if (showPanel) ...[
        const VerticalDivider(width: 1, thickness: 1, color: AppColors.border),
        Expanded(child: _formPanel()),
      ],
    ]);
  }

  // ── List Panel ────────────────────────────────────────────────────────────────

  Widget _listPanel() {
    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: AppColors.surface,
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          const Expanded(child: Text('Tax Groups',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary))),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: SizedBox(width: 16, height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          IconButton(icon: const Icon(Icons.refresh, size: 20), onPressed: _load, tooltip: 'Refresh'),
          if (_canAdd && !offline)
            FilledButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add'),
              onPressed: _openAdd,
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: SakalFieldCard(
          label: 'Search',
          editable: true,
          child: TextField(
            style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
            decoration: SakalFieldCard.bareDecoration.copyWith(
              hintText: 'Search groups…',
              hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled, fontWeight: FontWeight.normal),
              prefixIcon: const Icon(Icons.search, size: 16),
            ),
            onChanged: (v) => setState(() => _search = v.toLowerCase()),
          ),
        ),
      ),
      const Divider(height: 1, color: AppColors.border),
      if (_error != null) Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(child: Text(_error!, style: const TextStyle(color: AppColors.negative))),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ]),
      ),
      Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _buildList()),
    ]);
  }

  Widget _buildList() {
    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    final filtered = _groups.where((g) {
      if (_search.isEmpty) return true;
      return g.groupCode.toLowerCase().contains(_search) ||
             g.groupName.toLowerCase().contains(_search);
    }).toList();

    if (filtered.isEmpty) {
      return Center(child: Text(_search.isEmpty ? 'No tax groups configured.' : 'No results.',
          style: const TextStyle(color: AppColors.textSecondary)));
    }

    return ListView.builder(
      itemCount: filtered.length,
      itemBuilder: (ctx, i) {
        final g = filtered[i];
        final isSelected = _editing?.id == g.id && _panelMode == 'edit';
        final isInactive = !g.isActive;
        return InkWell(
          onTap: (_canEdit && !offline) ? () => _openEdit(g) : null,
          child: Container(
            color: isSelected
                ? ThemePresetConfig.all[ref.watch(themePresetProvider)]!.accent.withValues(alpha: 0.15)
                : (isInactive ? const Color(0xFFF9FAFB) : null),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: g.isActive ? AppColors.secondary : Colors.grey.shade300,
                child: Text(g.groupCode.substring(0, g.groupCode.length > 2 ? 2 : g.groupCode.length),
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(g.groupName, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                    color: isInactive ? AppColors.textDisabled : AppColors.textPrimary)),
                Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(g.applicableOn, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  if (isInactive)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: Colors.orange.shade100, borderRadius: BorderRadius.circular(4)),
                      child: const Text('Inactive', style: TextStyle(fontSize: 10, color: Colors.deepOrange)),
                    ),
                ]),
              ])),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') _openEdit(g);
                  if (v == 'delete') _deleteGroup(g);
                },
                itemBuilder: (_) => [
                  if (_canEdit && !offline) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (_canEdit && !offline) const PopupMenuItem(value: 'delete',
                      child: Text('Delete', style: TextStyle(color: AppColors.negative))),
                ],
              ),
            ]),
          ),
        );
      },
    );
  }

  // ── Form Panel ────────────────────────────────────────────────────────────────

  Widget _formTitleBlock(bool isEdit) => Text(
      isEdit ? 'Edit Tax Group' : 'New Tax Group',
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
          color: AppColors.textPrimary));

  Widget _formCloseButton() => IconButton(
      icon: const Icon(Icons.close, size: 18),
      onPressed: _closePanel);

  Widget _formActionButtons(bool isEdit) {
    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (isEdit ? _canEdit : _canAdd)
        FilledButton(
          onPressed: (_saving || offline) ? null : _saveGroup,
          child: _saving
              ? const SizedBox(width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(isEdit ? 'Update Group' : 'Save Group'),
        ),
    ]);
  }

  Widget _formPanel() {
    final isEdit = _panelMode == 'edit';
    final mobile = Responsive.isMobile(context);
    final isCompact = ref.watch(isCompactDensityProvider);
    final fieldStyle = SakalFieldCard.valueTextStyle(isCompact);
    InputDecoration bare({String? hint}) => hint == null
        ? SakalFieldCard.bareDecoration
        : SakalFieldCard.bareDecoration.copyWith(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled, fontWeight: FontWeight.normal),
          );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: AppColors.surface,
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
        child: mobile
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: _formTitleBlock(isEdit)),
                  _formCloseButton(),
                ]),
                const SizedBox(height: 10),
                _formActionButtons(isEdit),
              ])
            : Row(children: [
                Expanded(child: _formTitleBlock(isEdit)),
                _formActionButtons(isEdit),
                const SizedBox(width: 8),
                _formCloseButton(),
              ]),
      ),
      const Divider(height: 1, color: AppColors.border),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // Code + Name — Group Code is only editable while adding
              // (locked once a group exists, same as the pre-conversion
              // `enabled: !isEdit`), so it renders as a plain read-only
              // value on Edit rather than a disabled text field.
              SakalFieldRow(isMobile: mobile, spans: const [4, 8], children: [
                isEdit
                    ? SakalFieldCard.readOnly(label: 'Group Code', value: _codeCtrl.text)
                    : SakalFieldCard(
                        label: 'Group Code',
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
                  label: 'Group Name',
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

              // Applicable On — a 3-way toggle, not a text field/dropdown,
              // so it stays a plain SegmentedButton (already theme-reactive
              // app-wide per the design system) with a label styled to
              // match SakalFieldCard's own label typography.
              const Text('APPLICABLE ON', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700,
                  letterSpacing: 0.6, color: AppColors.textSecondary)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'SALES',    label: Text('Sales')),
                  ButtonSegment(value: 'PURCHASE', label: Text('Purchase')),
                  ButtonSegment(value: 'BOTH',     label: Text('Both')),
                ],
                selected: {_selApplicable},
                onSelectionChanged: (s) => setState(() => _selApplicable = s.first),
              ),
              const SizedBox(height: 14),

              SakalFieldCard(
                label: 'Description',
                editable: true,
                height: 70,
                child: TextFormField(
                  controller: _descCtrl,
                  maxLines: 2,
                  style: fieldStyle,
                  decoration: bare(),
                ),
              ),
              const SizedBox(height: 14),

              SakalFieldCard(
                label: 'Sort Order',
                editable: true,
                numeric: true,
                child: TextFormField(
                  controller: _sortCtrl,
                  textAlign: TextAlign.right,
                  keyboardType: TextInputType.number,
                  style: fieldStyle,
                  decoration: bare(),
                ),
              ),
              const SizedBox(height: 16),

              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Active', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                value: _formActive,
                activeThumbColor: AppColors.positive,
                onChanged: (v) => setState(() => _formActive = v),
              ),

              // Members section
              const SizedBox(height: 20),
              _membersSection(),
            ]),
          ),
        ),
      ),
    ]);
  }

  // ── Members Section ────────────────────────────────────────────────────────────

  Widget _membersSection() {
    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(children: [
        const Text('Tax Members', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const Spacer(),
        if (_canEdit && !offline) TextButton.icon(
          onPressed: _showAddMemberSheet,
          icon: const Icon(Icons.add, size: 16),
          label: const Text('Add Tax'),
        ),
      ]),
      Text('Drag to reorder. Compound taxes must appear after their source taxes.',
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
      const SizedBox(height: 10),
      if (_membersError != null)
        Row(children: [
          Expanded(child: Text(_membersError!, style: const TextStyle(color: AppColors.negative, fontSize: 13))),
          TextButton(onPressed: () => _loadMembers(_editing!), child: const Text('Retry')),
        ])
      else if (_members.isEmpty && _loadedMembers != null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('No members yet. Add taxes to this group.'),
        ),
      if (_members.isNotEmpty) ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        // ignore: deprecated_member_use
        onReorder: (oldIndex, newIndex) {
          setState(() {
            if (newIndex > oldIndex) newIndex -= 1;
            final item = _members.removeAt(oldIndex);
            _members.insert(newIndex, item);
            _renumber();
          });
        },
        children: [
          for (int i = 0; i < _members.length; i++)
            _memberTile(_members[i], i),
        ],
      ),
    ],
  );
  }

  Widget _memberTile(TaxGroupMemberModel m, int index) {
    final tax = _taxById(m.taxId);
    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    return Card(
      key: ValueKey(m.taxId),
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: ListTile(
        dense: true,
        leading: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.drag_handle, color: Colors.grey),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 12,
            backgroundColor: AppColors.primary.withValues(alpha: 0.12),
            child: Text('${m.sequenceNo}',
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primary)),
          ),
        ]),
        title: Text(m.taxCode.isNotEmpty ? '[${m.taxCode}] ${m.taxName}'
            : '[${tax?.taxCode ?? '?'}] ${tax?.taxName ?? '?'}',
            style: const TextStyle(fontSize: 13)),
        subtitle: Text(tax?.taxTypeCode ?? '', style: const TextStyle(fontSize: 11)),
        trailing: (_canEdit && !offline) ? IconButton(
          icon: const Icon(Icons.close, size: 18),
          color: AppColors.negative,
          onPressed: () => _removeMember(index),
        ) : null,
      ),
    );
  }
}
