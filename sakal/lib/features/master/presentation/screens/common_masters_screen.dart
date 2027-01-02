import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/mobile_document_list.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../data/models/common_master_model.dart';
import '../../data/models/common_master_type_model.dart';
import '../providers/common_masters_providers.dart';

part 'common_masters_phone.dart';

// ── Inline edit state for a single row ────────────────────────────────────────

class _EditState {
  final TextEditingController descCtrl;
  final TextEditingController shortNameCtrl;
  final TextEditingController sortOrderCtrl;
  bool isActive;

  _EditState({
    String desc      = '',
    String shortName = '',
    String sortOrder = '0',
    this.isActive    = true,
  })  : descCtrl      = TextEditingController(text: desc),
        shortNameCtrl = TextEditingController(text: shortName),
        sortOrderCtrl = TextEditingController(text: sortOrder);

  void dispose() {
    descCtrl.dispose();
    shortNameCtrl.dispose();
    sortOrderCtrl.dispose();
  }

  bool get isValid => descCtrl.text.trim().isNotEmpty;

  /// True once the user typed anything worth keeping.
  bool changedFrom(CommonMasterModel? m) => m == null
      ? descCtrl.text.trim().isNotEmpty || shortNameCtrl.text.trim().isNotEmpty
      : descCtrl.text.trim() != m.description ||
          shortNameCtrl.text.trim() != (m.shortName ?? '') ||
          sortOrderCtrl.text.trim() != m.sortOrder.toString() ||
          isActive != m.isActive;
}

// ── Screen ─────────────────────────────────────────────────────────────────────

class CommonMastersScreen extends ConsumerStatefulWidget {
  const CommonMastersScreen({super.key});

  @override
  ConsumerState<CommonMastersScreen> createState() =>
      _CommonMastersScreenState();
}

class _CommonMastersScreenState extends ConsumerState<CommonMastersScreen>
    with ScreenPermissionMixin<CommonMastersScreen>, ScreenHeaderMixin<CommonMastersScreen> {
  @override String get screenName => RouteNames.commonMasters;

  @override
  ScreenHeaderInfo buildScreenHeader() => Responsive.isMobile(context)
      ? ScreenHeaderInfo(
          title: 'Common masters',
          subtitle: _selectedTypeId == null ? 'Shared lookup values' : _selectedTypeName,
          mobileBackgroundColor: pine,
        )
      : const ScreenHeaderInfo(
          title: 'Common Masters',
          helpText: 'Shared lookup values used in various screens',
        );

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  // Newest masters request; an older reply (previous type or search) is dropped.
  int _mastersVersion = 0;
  // Bumped to remount the desktop type field after a cancelled change.
  int _typeFieldGen = 0;
  final _searchCtrl = TextEditingController();
  // Phone editor state outlives its sheet's closing animation.
  final _retired = <_EditState>[];

  List<CommonMasterTypeModel> _types   = [];
  List<CommonMasterModel>     _masters = [];

  String? _selectedTypeId;
  String  _search       = '';
  int     _offset       = 0;
  bool    _hasMore      = true;
  static const _pageSize = 50;

  bool    _loadingTypes   = true;
  bool    _loadingMasters = false;
  String? _error;
  bool    _saving = false;

  // Inline add row state (null = not adding)
  _EditState? _addState;

  // Inline edit: map from master id → edit state
  final Map<String, _EditState> _editStates = {};

  final _searchDebounce = ValueNotifier<String>('');

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      if (_searchCtrl.text != _search) _onSearchChanged(_searchCtrl.text);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadTypes());
  }

  @override
  void dispose() {
    _addState?.dispose();
    for (final s in _editStates.values) { s.dispose(); }
    for (final s in _retired) { s.dispose(); }
    _searchCtrl.dispose();
    _searchDebounce.dispose();
    super.dispose();
  }

  // ── Load master types ──────────────────────────────────────────────────────

  Future<void> _loadTypes() async {
    setState(() { _loadingTypes = true; _error = null; });
    try {
      final types = await ref.read(commonMastersRepositoryProvider).getTypes();
      if (!mounted) return;
      setState(() {
        _types         = types;
        _loadingTypes  = false;
        _selectedTypeId = types.isNotEmpty ? types.first.id : null;
      });
      if (_selectedTypeId != null) await _loadMasters(reset: true);
    } catch (e, st) {
      AppLogger.error('CommonMastersTypes', e, st);
      if (mounted) setState(() { _loadingTypes = false; _error = ErrorPresenter.format(e, action: 'load the master types'); });
    }
  }

  // ── Load masters for selected type ────────────────────────────────────────

  Future<void> _loadMasters({bool reset = false}) async {
    if (_selectedTypeId == null) return;
    final session = ref.read(sessionProvider)!;
    final version = ++_mastersVersion;
    final typeId = _selectedTypeId!;

    if (reset) {
      setState(() { _offset = 0; _hasMore = true; _masters = []; });
    }

    setState(() { _loadingMasters = true; _error = null; });
    try {
      final results = await ref.read(commonMastersRepositoryProvider).getMasters(
        clientId:  session.clientId,
        companyId: session.companyId,
        typeId:    typeId,
        search:    _search.isEmpty ? null : _search,
        limit:     _pageSize,
        offset:    _offset,
      );
      if (!mounted || version != _mastersVersion) return;
      setState(() {
        if (reset) {
          _masters = results;
        } else {
          _masters = [..._masters, ...results];
        }
        _hasMore        = results.length == _pageSize;
        _offset         = _masters.length;
        _loadingMasters = false;
      });
    } catch (e, st) {
      AppLogger.error('CommonMastersLoad', e, st);
      if (mounted && version == _mastersVersion) {
        setState(() { _loadingMasters = false; _error = ErrorPresenter.format(e, action: 'load the records'); });
      }
    }
  }

  // ── Search debounce ────────────────────────────────────────────────────────

  void _onSearchChanged(String value) {
    _search = value;
    Future.delayed(const Duration(milliseconds: 300), () {
      if (_search == value && mounted) _loadMasters(reset: true);
    });
  }

  // ── Save (add or edit) ─────────────────────────────────────────────────────

  Future<void> _saveNew() async {
    if (_addState == null || !_addState!.isValid) return;
    final session = ref.read(sessionProvider)!;
    setState(() { _saving = true; });
    try {
      await ref.read(commonMastersRepositoryProvider).saveMaster({
        'client_id':   session.clientId,
        'company_id':  session.companyId,
        'type_id':     _selectedTypeId,
        'description': _addState!.descCtrl.text.trim(),
        if (_addState!.shortNameCtrl.text.trim().isNotEmpty)
          'short_name': _addState!.shortNameCtrl.text.trim(),
        'sort_order':  int.tryParse(_addState!.sortOrderCtrl.text) ?? 0,
        'is_active':   _addState!.isActive,
        'created_by':  session.userId,
        'updated_by':  session.userId,
      });
      _addState!.dispose();
      setState(() { _addState = null; _saving = false; });
      await _loadMasters(reset: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Record saved.'),
          backgroundColor: AppColors.positive,
        ));
      }
    } catch (e, st) {
      AppLogger.error('CommonMastersAddSave', e, st);
      if (mounted) setState(() { _saving = false; });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorPresenter.format(e, action: 'save this record')),
          backgroundColor: AppColors.negative,
        ));
      }
    }
  }

  Future<void> _saveEdit(CommonMasterModel master) async {
    final state = _editStates[master.id];
    if (state == null || !state.isValid) return;
    final session = ref.read(sessionProvider)!;
    setState(() { _saving = true; });
    try {
      await ref.read(commonMastersRepositoryProvider).saveMaster({
        'id':          master.id,
        'client_id':   master.clientId,
        'company_id':  master.companyId,
        'type_id':     master.typeId,
        'description': state.descCtrl.text.trim(),
        'short_name':  state.shortNameCtrl.text.trim().isEmpty
            ? null
            : state.shortNameCtrl.text.trim(),
        'sort_order':  int.tryParse(state.sortOrderCtrl.text) ?? 0,
        'is_active':   state.isActive,
        'updated_by':  session.userId,
        'updated_at':  DateTime.now().toIso8601String(),
      });
      state.dispose();
      setState(() { _editStates.remove(master.id); _saving = false; });
      await _loadMasters(reset: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Record updated.'),
          backgroundColor: AppColors.positive,
        ));
      }
    } catch (e, st) {
      AppLogger.error('CommonMastersEditSave', e, st);
      if (mounted) setState(() { _saving = false; });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorPresenter.format(e, action: 'update this record')),
          backgroundColor: AppColors.negative,
        ));
      }
    }
  }

  void _cancelEdit(String masterId) {
    _editStates[masterId]?.dispose();
    setState(() => _editStates.remove(masterId));
  }

  void _cancelAdd() {
    _addState?.dispose();
    setState(() => _addState = null);
  }

  void _startAdd() {
    _addState?.dispose();
    setState(() => _addState = _EditState());
  }

  void _startEdit(CommonMasterModel m) {
    _editStates[m.id]?.dispose();
    setState(() {
      _editStates[m.id] = _EditState(
        desc:      m.description,
        shortName: m.shortName ?? '',
        sortOrder: m.sortOrder.toString(),
        isActive:  m.isActive,
      );
    });
  }

  bool get _hasPendingEdits =>
      (_addState?.changedFrom(null) ?? false) ||
      _editStates.entries.any((e) => e.value.changedFrom(_masters.where((m) => m.id == e.key).firstOrNull));

  /// Switches the master type, asking first when an open edit would be lost.
  Future<void> _selectType(String typeId) async {
    if (typeId == _selectedTypeId) return;
    if (_hasPendingEdits) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Discard unsaved changes?'),
          content: Text('The $_selectedTypeName record you are editing has not been saved.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c, rootNavigator: true).pop(false), child: const Text('Keep editing')),
            TextButton(onPressed: () => Navigator.of(c, rootNavigator: true).pop(true), child: const Text('Discard')),
          ],
        ),
      );
      if (discard != true || !mounted) {
        if (mounted) setState(() => _typeFieldGen++);
        return;
      }
    }
    _cancelAdd();
    for (final id in _editStates.keys.toList()) { _cancelEdit(id); }
    setState(() => _selectedTypeId = typeId);
    await _loadMasters(reset: true);
  }

  /// Saves one record for [typeId]; returns the problem, or null on success.
  Future<String?> _saveRecord(_EditState state, CommonMasterModel? master, String typeId) async {
    if (!state.isValid) return 'Enter a description.';
    final session = ref.read(sessionProvider)!;
    setState(() => _saving = true);
    try {
      final shortName = state.shortNameCtrl.text.trim();
      await ref.read(commonMastersRepositoryProvider).saveMaster(master == null
          ? {
              'client_id':   session.clientId,
              'company_id':  session.companyId,
              'type_id':     typeId,
              'description': state.descCtrl.text.trim(),
              if (shortName.isNotEmpty) 'short_name': shortName,
              'sort_order':  int.tryParse(state.sortOrderCtrl.text) ?? 0,
              'is_active':   state.isActive,
              'created_by':  session.userId,
              'updated_by':  session.userId,
            }
          : {
              'id':          master.id,
              'client_id':   master.clientId,
              'company_id':  master.companyId,
              'type_id':     master.typeId,
              'description': state.descCtrl.text.trim(),
              'short_name':  shortName.isEmpty ? null : shortName,
              'sort_order':  int.tryParse(state.sortOrderCtrl.text) ?? 0,
              'is_active':   state.isActive,
              'updated_by':  session.userId,
              'updated_at':  DateTime.now().toIso8601String(),
            });
      if (mounted) setState(() => _saving = false);
      if (mounted && typeId == _selectedTypeId) unawaited(_loadMasters(reset: true));
      return null;
    } catch (e, st) {
      AppLogger.error('CommonMastersPhoneSave', e, st);
      if (mounted) setState(() => _saving = false);
      return ErrorPresenter.format(e, action: master == null ? 'save this record' : 'update this record');
    }
  }

  // ── Selected type name ─────────────────────────────────────────────────────

  String get _selectedTypeName {
    if (_selectedTypeId == null) return 'Master';
    return _types.firstWhere((t) => t.id == _selectedTypeId,
        orElse: () => const CommonMasterTypeModel(
            id: '', typeKey: '', typeName: 'Master', isActive: true)).typeName;
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // Title/subtitle live in the shared TopBar via ScreenHeaderMixin — not
    // rendered here as body content.
    refreshScreenHeader();
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final isMobile  = Responsive.isMobile(context);
    if (isMobile) return _CommonMastersPhone(this);

    final canAddNow  = canAdd  && !isOffline;
    final canEditNow = canEdit && !isOffline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOffline) const OfflineBanner(),

        const SizedBox(height: 12),

        // ── Type selector + search + add button ───────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: isMobile
              ? _buildControlsMobile(canAddNow)
              : _buildControlsDesktop(canAddNow),
        ),

        const SizedBox(height: 12),

        // ── Error banner ──────────────────────────────────────────────────
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.negative.withValues(alpha: 0.08),
                border: Border.all(color: AppColors.negative.withValues(alpha: 0.3)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(children: [
                const Icon(Icons.error_outline, color: AppColors.negative, size: 16),
                const SizedBox(width: 8),
                Expanded(child: Text(_error!,
                    style: const TextStyle(color: AppColors.negative, fontSize: 13))),
                TextButton(
                  onPressed: () => _loadMasters(reset: true),
                  child: const Text('Retry'),
                ),
              ]),
            ),
          ),

        // ── Content ────────────────────────────────────────────────────────
        Expanded(
          child: _loadingTypes || (_loadingMasters && _masters.isEmpty)
              ? const Center(child: CircularProgressIndicator())
              : _masters.isEmpty && _addState == null
                  ? _buildEmpty(canAddNow)
                  : isMobile
                      ? _buildMobileList(canEditNow)
                      : _buildDesktopTable(canEditNow),
        ),
      ],
    );
  }

  // ── Controls ──────────────────────────────────────────────────────────────

  Widget _buildControlsDesktop(bool canAdd) {
    return Row(
      children: [
        SizedBox(
          width: 200,
          child: _typeDropdown(),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 120, maxWidth: 240),
            child: _searchField(),
          ),
        ),
        const SizedBox(width: 12),
        if (canAdd)
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 16),
            label: Text('Add $_selectedTypeName'),
            onPressed: _addState != null ? null : _startAdd,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
          ),
      ],
    );
  }

  Widget _buildControlsMobile(bool canAdd) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _typeDropdown(),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _searchField()),
          if (canAdd) ...[
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _addState != null ? null : _startAdd,
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 40),
                padding: EdgeInsets.zero,
              ),
              child: const Icon(Icons.add, size: 18),
            ),
          ],
        ]),
      ],
    );
  }

  Widget _typeDropdown() {
    if (_loadingTypes) {
      return DropdownButtonFormField<String>(
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Master Type',
          border: OutlineInputBorder(),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          suffixIcon: Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
        initialValue: null,
        items: null,
        onChanged: null,
      );
    }

    if (_types.isEmpty) {
      return DropdownButtonFormField<String>(
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Master Type',
          border: OutlineInputBorder(),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          hintText: 'No master types are set up',
        ),
        initialValue: null,
        items: null,
        onChanged: null,
      );
    }

    final selectedRows = _types.where((t) => t.id == _selectedTypeId).toList();
    final selectedDisplay = selectedRows.isNotEmpty ? selectedRows.first.typeName : '';
    return SakalAutocomplete<CommonMasterTypeModel>(
      key: ValueKey('$_selectedTypeId#$_typeFieldGen'),
      initialValue: TextEditingValue(text: selectedDisplay),
      displayStringForOption: (t) => t.typeName,
      optionsBuilder: (v) {
        final q = v.text.toLowerCase().trim();
        return q.isEmpty
            ? _types
            : _types.where((t) => t.typeName.toLowerCase().contains(q));
      },
      onSelected: (t) => _selectType(t.id),
      decoration: const InputDecoration(
        labelText: 'Master Type',
        border: OutlineInputBorder(),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
  }

  Widget _searchField() {
    return SakalFieldCard(
      label: 'Search',
      editable: true,
      child: TextFormField(
        controller: _searchCtrl,
        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
        decoration: SakalFieldCard.bareDecoration.copyWith(
          hintText: 'Search…',
          hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled, fontWeight: FontWeight.normal),
          prefixIcon: const Icon(Icons.search, size: 16),
        ),
      ),
    );
  }

  // ── Empty state ────────────────────────────────────────────────────────────

  Widget _buildEmpty(bool canAdd) {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.list_alt_outlined, size: 52, color: Color(0xFFADB5BD)),
        const SizedBox(height: 14),
        Text(
          'No $_selectedTypeName records found.',
          style: const TextStyle(color: Color(0xFF6B7280), fontSize: 14),
        ),
        if (canAdd) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.add, size: 16),
            label: Text('Add $_selectedTypeName'),
            onPressed: _startAdd,
          ),
        ],
      ]),
    );
  }

  // ── Desktop table ──────────────────────────────────────────────────────────

  Widget _buildDesktopTable(bool canEdit) {
    final headerColor = ThemePresetConfig.all[ref.watch(themePresetProvider)]!.primary;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Header row
        Container(
          decoration: BoxDecoration(
            color: headerColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
          ),
          child: Row(children: [
            _colHdr('Description',  flex: 4),
            _colHdr('Short Name',   flex: 2),
            _colHdr('Sort Order',   flex: 2, numeric: true),
            _colHdr('Active',       flex: 1),
            _colHdr('',             flex: 2),
          ]),
        ),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade200),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
          ),
          child: Column(children: [
            // Inline add row
            if (_addState != null) ...[
              _buildDesktopEditRow(
                state:    _addState!,
                onSave:   _saveNew,
                onCancel: _cancelAdd,
                isNew:    true,
              ),
              Divider(height: 1, color: Colors.grey.shade200),
            ],

            // Existing rows
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _masters.length,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: Colors.grey.shade200),
              itemBuilder: (_, i) {
                final m = _masters[i];
                final editState = _editStates[m.id];
                return editState != null
                    ? _buildDesktopEditRow(
                        state:    editState,
                        onSave:   () => _saveEdit(m),
                        onCancel: () => _cancelEdit(m.id),
                        isNew:    false,
                      )
                    : _buildDesktopReadRow(m, canEdit);
              },
            ),

            // Load more
            if (_hasMore && !_loadingMasters)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: TextButton(
                  onPressed: _loadMasters,
                  child: const Text('Load more'),
                ),
              ),
            if (_loadingMasters && _masters.isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: CircularProgressIndicator(),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _colHdr(String label, {int flex = 1, bool numeric = false}) => Expanded(
        flex: flex,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Text(label,
              textAlign: numeric ? TextAlign.right : TextAlign.left,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
        ),
      );

  Widget _buildDesktopReadRow(CommonMasterModel m, bool canEdit) {
    final tint = ThemePresetConfig.all[ref.watch(themePresetProvider)]!.primary;
    return Container(
      color: Colors.white,
      child: Row(children: [
        Expanded(
          flex: 4,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(m.description,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          ),
        ),
        Expanded(
          flex: 2,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: m.shortName != null
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(m.shortName!,
                        style: TextStyle(
                            fontSize: 12, color: tint,
                            fontWeight: FontWeight.w600)),
                  )
                : const Text('—',
                    style: TextStyle(color: Color(0xFFADB5BD), fontSize: 13)),
          ),
        ),
        Expanded(
          flex: 2,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text('${m.sortOrder}',
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 14, color: Color(0xFF6B7280))),
          ),
        ),
        Expanded(
          flex: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Icon(
              m.isActive ? Icons.check_circle_outline : Icons.cancel_outlined,
              size: 18,
              color: m.isActive ? AppColors.positive : AppColors.negative,
            ),
          ),
        ),
        Expanded(
          flex: 2,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: canEdit
                ? TextButton.icon(
                    icon: const Icon(Icons.edit_outlined, size: 14),
                    label: const Text('Edit'),
                    onPressed: () => _startEdit(m),
                    style: TextButton.styleFrom(
                        minimumSize: const Size(60, 36)),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ]),
    );
  }

  Widget _buildDesktopEditRow({
    required _EditState state,
    required VoidCallback onSave,
    required VoidCallback onCancel,
    required bool isNew,
  }) {
    final tint = ThemePresetConfig.all[ref.watch(themePresetProvider)]!.primary;
    return StatefulBuilder(
      builder: (_, setRowState) => Container(
        color: tint.withValues(alpha: 0.04),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(children: [
          // Description
          Expanded(
            flex: 4,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextFormField(
                controller: state.descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Description *',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                onChanged: (_) => setRowState(() {}),
              ),
            ),
          ),
          // Short Name
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextFormField(
                controller: state.shortNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Short Name',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              ),
            ),
          ),
          // Sort Order
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextFormField(
                controller: state.sortOrderCtrl,
                textAlign: TextAlign.right,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Order',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              ),
            ),
          ),
          // Active
          Expanded(
            flex: 1,
            child: Checkbox(
              value: state.isActive,
              onChanged: (v) => setRowState(() => state.isActive = v ?? true),
            ),
          ),
          // Save / Cancel
          Expanded(
            flex: 2,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              FilledButton(
                onPressed: _saving || !state.isValid ? null : onSave,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(56, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 14, height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('Save', style: TextStyle(fontSize: 13)),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: _saving ? null : onCancel,
                style: TextButton.styleFrom(
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: const Text('Cancel'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  // ── Mobile cards ────────────────────────────────────────────────────────────

  Widget _buildMobileList(bool canEdit) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: _masters.length +
          (_addState != null ? 1 : 0) +
          (_hasMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        int idx = i;

        // Inline add card at top
        if (_addState != null) {
          if (idx == 0) return _buildMobileEditCard(_addState!, _saveNew, _cancelAdd, true);
          idx--;
        }

        // Load more button
        if (idx == _masters.length) {
          return _hasMore
              ? Center(
                  child: TextButton(
                    onPressed: _loadMasters,
                    child: const Text('Load more'),
                  ),
                )
              : const SizedBox.shrink();
        }

        final m = _masters[idx];
        final editState = _editStates[m.id];
        return editState != null
            ? _buildMobileEditCard(
                editState, () => _saveEdit(m), () => _cancelEdit(m.id), false)
            : _buildMobileReadCard(m, canEdit);
      },
    );
  }

  Widget _buildMobileReadCard(CommonMasterModel m, bool canEdit) {
    final tint = ThemePresetConfig.all[ref.watch(themePresetProvider)]!.primary;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(m.description,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                          color: AppColors.textPrimary)),
                ),
                if (m.shortName != null)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(m.shortName!,
                        style: TextStyle(
                            fontSize: 11,
                            color: tint,
                            fontWeight: FontWeight.w600)),
                  ),
              ]),
              const SizedBox(height: 4),
              Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('Order: ${m.sortOrder}',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF6B7280))),
                Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Icon(
                    m.isActive ? Icons.check_circle_outline : Icons.cancel_outlined,
                    size: 14,
                    color: m.isActive ? AppColors.positive : AppColors.negative,
                  ),
                  Text(
                    m.isActive ? 'Active' : 'Inactive',
                    style: TextStyle(
                      fontSize: 12,
                      color: m.isActive ? AppColors.positive : AppColors.negative,
                    ),
                  ),
                ]),
              ]),
            ]),
          ),
          if (canEdit)
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 18),
              color: tint,
              tooltip: 'Edit',
              onPressed: () => _startEdit(m),
            ),
        ]),
      ),
    );
  }

  Widget _buildMobileEditCard(
    _EditState state,
    VoidCallback onSave,
    VoidCallback onCancel,
    bool isNew,
  ) {
    final tint = ThemePresetConfig.all[ref.watch(themePresetProvider)]!.primary;
    return StatefulBuilder(
      builder: (_, setRowState) => Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: tint.withValues(alpha: 0.4), width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            TextFormField(
              controller: state.descCtrl,
              decoration: const InputDecoration(
                labelText: 'Description *',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setRowState(() {}),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: state.shortNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Short Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 90,
                child: TextFormField(
                  controller: state.sortOrderCtrl,
                  textAlign: TextAlign.right,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Order',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Checkbox(
                value: state.isActive,
                onChanged: (v) => setRowState(() => state.isActive = v ?? true),
              ),
              const Text('Active', style: TextStyle(fontSize: 14)),
              const Spacer(),
              TextButton(
                onPressed: _saving ? null : onCancel,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _saving || !state.isValid ? null : onSave,
                child: _saving
                    ? const SizedBox(
                        width: 14, height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('Save'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
