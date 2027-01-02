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
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../data/models/category_level_model.dart';
import '../../data/models/item_category_model.dart';
import '../../data/models/product_flag_type_model.dart';
import '../../domain/repositories/item_categories_repository.dart';
import '../providers/item_categories_providers.dart';

part 'item_categories_phone.dart';

class ItemCategoriesScreen extends ConsumerStatefulWidget {
  const ItemCategoriesScreen({super.key});

  @override
  ConsumerState<ItemCategoriesScreen> createState() => _ItemCategoriesScreenState();
}

class _ItemCategoriesScreenState extends ConsumerState<ItemCategoriesScreen>
    with ScreenPermissionMixin<ItemCategoriesScreen>, ScreenHeaderMixin<ItemCategoriesScreen> {
  @override String get screenName => '/master/item-categories';

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final offline = ref.read(sessionProvider)?.offlineMode ?? false;
    if (Responsive.isMobile(context)) {
      final node = _editNode;
      return ScreenHeaderInfo(
        title: _panelMode == 'add'
            ? 'New ${_levelLabel(_formLevel ?? 1).toLowerCase()}'
            : _panelMode == 'edit'
                ? (node?.categoryName ?? 'Category')
                : 'Item categories',
        subtitle: _panelMode == 'none' ? '${_flat.length} categories' : _levelLabel(_formLevel ?? 1),
        mobileBackgroundColor: pine,
      );
    }
    return ScreenHeaderInfo(
      title: 'Item Categories',
      subtitle: '${_flat.length} categories  ·  ${_levels.length} levels configured',
      actions: [
        if (_saving)
          const Padding(
            padding: EdgeInsets.only(right: 12),
            child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        // Hidden while the add/edit panel is already open — having both
        // "+Add {Level}" and the panel's own Save visible at once left the
        // user unsure which one to use.
        if (_canAdd && _levels.isNotEmpty && _panelMode == 'none' && !offline)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: _saving ? null : () => _openAdd(),
              icon: const Icon(Icons.add, size: 18),
              label: Text('Add ${_levelLabel(1)}'),
            ),
          ),
      ],
    );
  }
  // Data
  List<CategoryLevelModel>               _levels     = [];
  List<ProductFlagTypeModel>             _flagTypes  = [];
  List<ItemCategoryModel>                _flat       = [];
  List<ItemCategoryModel>                _roots      = [];
  Map<String, List<ItemCategoryModel>>   _childMap   = {};
  bool    _loading = true;
  bool    _saving  = false;
  String? _error;

  // Tree state
  final Set<String> _expanded = {};
  final ScrollController _treeScrollController = ScrollController();

  // Panel state: 'none' | 'add' | 'edit'
  String              _panelMode = 'none';
  ItemCategoryModel?  _editNode;

  // Form
  final _nameCtrl  = TextEditingController();
  final _shortCtrl = TextEditingController();
  final _sortCtrl  = TextEditingController();
  final _formKey   = GlobalKey<FormState>();
  int?                _formLevel;
  String?             _formParentId;
  bool                _formActive = true;
  Map<String, bool>   _formFlags  = {};   // flag_key → current toggle value

  late ItemCategoriesRepository _repo;

  // Phone: the branch being browsed (null = top level) and the open form's
  // unsaved-change flag.
  String? _branchId;
  bool _dirty = false;
  final _searchCtrl = TextEditingController();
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _repo = ref.read(itemCategoriesRepositoryProvider);
      _load();
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _shortCtrl.dispose();
    _sortCtrl.dispose();
    _searchCtrl.dispose();
    _treeScrollController.dispose();
    super.dispose();
  }

  // ── Permission helper ───────────────────────────────────────────────────────
  bool get _canAdd  => canAdd;
  bool get _canEdit => canEdit;

  // ── Data ────────────────────────────────────────────────────────────────────
  Future<void> _load() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _repo.getLevels(clientId: session.clientId, companyId: session.companyId),
        _repo.getFlagTypes(clientId: session.clientId, companyId: session.companyId),
        _repo.getCategories(clientId: session.clientId, companyId: session.companyId),
      ]);
      final levels    = results[0] as List<CategoryLevelModel>;
      final flagTypes = results[1] as List<ProductFlagTypeModel>;
      final cats      = results[2] as List<ItemCategoryModel>;
      if (!mounted) return;
      _indexTree(levels, flagTypes, cats);
      // The browsed branch may have been deleted meanwhile.
      if (_branchId != null && !cats.any((c) => c.id == _branchId)) _branchId = null;
    } catch (e, st) {
      AppLogger.error('ItemCategoriesLoad', e, st);
      if (mounted) setState(() => _error = ErrorPresenter.format(e, action: 'load the categories'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _indexTree(List<CategoryLevelModel> levels,
      List<ProductFlagTypeModel> flagTypes, List<ItemCategoryModel> cats) {
    _levels    = levels;
    _flagTypes = flagTypes;
    _flat      = cats;
    _roots    = cats.where((c) => c.parentId == null).toList();
    _childMap = {};
    for (final cat in cats) {
      if (cat.parentId != null) {
        _childMap.putIfAbsent(cat.parentId!, () => []).add(cat);
      }
    }
  }

  String _levelLabel(int levelNo) {
    final found = _levels.where((l) => l.levelNo == levelNo).firstOrNull;
    return found?.levelLabel ?? 'Level $levelNo';
  }

  int get _maxLevel => _levels.isEmpty ? 4 : _levels.map((l) => l.levelNo).reduce((a,b) => a > b ? a : b);

  // ── Panel ───────────────────────────────────────────────────────────────────
  // Build flags map: use parent/node flags if set, else fall back to flag type default
  Map<String, bool> _initFlags({Map<String, bool>? inherit}) {
    return {
      for (final ft in _flagTypes)
        ft.flagKey: inherit?.containsKey(ft.flagKey) == true
            ? inherit![ft.flagKey]!
            : ft.defaultValue,
    };
  }

  void _openAdd({ItemCategoryModel? parent}) {
    _editNode     = null;
    _nameCtrl.clear();
    _shortCtrl.clear();
    _sortCtrl.text = '0';
    _formActive   = true;
    _formParentId = parent?.id;
    _formLevel    = parent == null ? 1 : (parent.levelNo + 1);
    _formFlags    = _initFlags(inherit: parent?.flags);
    _dirty        = false;
    setState(() => _panelMode = 'add');
  }

  void _openEdit(ItemCategoryModel node) {
    _editNode       = node;
    _nameCtrl.text  = node.categoryName;
    _shortCtrl.text = node.categoryShort ?? '';
    _sortCtrl.text  = node.sortOrder.toString();
    _formActive     = node.isActive;
    _formLevel      = node.levelNo;
    _formParentId   = node.parentId;
    _formFlags      = _initFlags(inherit: node.flags);
    _dirty          = false;
    setState(() => _panelMode = 'edit');
  }

  void _closePanel() => setState(() => _panelMode = 'none');

  /// The phone form has no Form widget; the same rules, as a message.
  String? _formProblem() {
    if (_nameCtrl.text.trim().isEmpty) return 'Enter a name.';
    if ((_formLevel ?? 1) > 1 && _formParentId == null) {
      return 'Choose the parent ${_levelLabel((_formLevel ?? 2) - 1).toLowerCase()}.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final form = _formKey.currentState;
    if (form != null) {
      if (!form.validate()) return;
    } else {
      final problem = _formProblem();
      if (problem != null) {
        _showMsg(problem);
        return;
      }
    }
    if (_formLevel == null) return;
    final savedName = _nameCtrl.text.trim();

    final session      = ref.read(sessionProvider)!;
    final isEdit       = _editNode != null;
    final oldFlags     = _editNode?.flags ?? {};
    final flagsChanged = isEdit && !_mapsEqual(oldFlags, _formFlags);

    setState(() => _saving = true);
    try {
      final payload = {
        if (_editNode?.id != null) 'id': _editNode!.id,
        'client_id':     session.clientId,
        'company_id':    session.companyId,
        if (_formParentId != null) 'parent_id': _formParentId,
        'level_no':      _formLevel,
        'category_name': _nameCtrl.text.trim(),
        if (_shortCtrl.text.trim().isNotEmpty) 'category_short': _shortCtrl.text.trim(),
        'flags':         _formFlags,
        'sort_order':    int.tryParse(_sortCtrl.text) ?? 0,
        'is_active':     _formActive,
        'is_deleted':    false,
        'updated_by':    session.userId,
        'updated_at':    DateTime.now().toIso8601String(),
        if (!isEdit) 'created_by': session.userId,
      };
      await _repo.saveCategory(payload);

      // Cascade flags to sub-categories if flags changed on an existing node
      if (flagsChanged && _editNode?.id != null) {
        final childIds = _getSubtreeIds(_editNode!.id!, excludeRoot: true);
        if (childIds.isNotEmpty) {
          final cascade = await _showCascadeDialog(childIds.length);
          if (cascade == true) {
            await _repo.cascadeFlagsToChildren(
              childIds: childIds,
              flags:    _formFlags,
              userId:   session.userId,
            );
          }
        }
      }

      _dirty = false;
      _closePanel();
      await _load();
      if (mounted && Responsive.isMobile(context)) showMasterSaved(context, '$savedName saved.');
    } catch (e, st) {
      AppLogger.error('ItemCategoriesSave', e, st);
      _showMsg(ErrorPresenter.format(e, action: 'save this category'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // Collect all descendant IDs from the in-memory tree
  List<String> _getSubtreeIds(String rootId, {bool excludeRoot = false}) {
    final result = <String>[];
    final queue  = [rootId];
    while (queue.isNotEmpty) {
      final id  = queue.removeAt(0);
      if (!excludeRoot || id != rootId) result.add(id);
      queue.addAll((_childMap[id] ?? []).map((c) => c.id!));
    }
    return result;
  }

  bool _mapsEqual(Map<String, bool> a, Map<String, bool> b) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (b[k] != a[k]) return false;
    }
    return true;
  }

  Future<bool?> _showCascadeDialog(int count) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apply to Sub-Categories?'),
        content: Text(
            'You changed the flags on this category.\n\n'
            'Apply the same flags to all $count sub-categories underneath?\n\n'
            'Choosing "No" only updates this category — children keep their own settings.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No — this category only'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Yes — update all $count sub-categories'),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(ItemCategoryModel node) async {
    final bool hasKids;
    try {
      hasKids = await _repo.hasChildren(node.id!);
    } catch (e, st) {
      AppLogger.error('ItemCategoriesDeleteCheck', e, st);
      _showMsg(ErrorPresenter.format(e, action: 'check this category before deleting it'));
      return;
    }
    if (!mounted) return;
    if (hasKids) {
      _showMsg('Cannot delete "${node.categoryName}" — it has sub-categories. Delete those first.');
      return;
    }
    final session = ref.read(sessionProvider)!;
    final String? blockReason;
    try {
      blockReason = await _repo.canDeleteCategory(
        clientId: session.clientId, companyId: session.companyId, categoryId: node.id!,
      );
    } catch (e, st) {
      AppLogger.error('ItemCategoriesDeleteCheck', e, st);
      _showMsg(ErrorPresenter.format(e, action: 'check this category before deleting it'));
      return;
    }
    if (!mounted) return;
    if (blockReason != null) {
      _showMsg(blockReason);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Category?'),
        content: Text('Remove "${node.categoryName}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.negative),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _saving = true);
    try {
      await _repo.softDeleteCategory(
        id: node.id!,
        userId: ref.read(sessionProvider)!.userId,
      );
      if (_editNode?.id == node.id) _closePanel();
      await _load();
    } catch (e, st) {
      AppLogger.error('ItemCategoriesDelete', e, st);
      _showMsg(ErrorPresenter.format(e, action: 'delete this category'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      showMasterProblem(context, 'Item categories', msg);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ── Build ───────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    // Title/subtitle/Add-button live in the shared TopBar via
    // ScreenHeaderMixin — not rendered here as body content.
    refreshScreenHeader();
    if (Responsive.isMobile(context)) return _CategoriesPhone(this);
    final isWide = Responsive.isDesktop(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (ref.read(sessionProvider)?.offlineMode == true)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: OfflineBanner(),
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.error_outline, size: 16, color: AppColors.negative),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(_error!,
                              style: const TextStyle(color: AppColors.negative, fontSize: 13)),
                        ),
                        TextButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh, size: 14),
                          label: const Text('Retry'),
                          style: TextButton.styleFrom(foregroundColor: AppColors.negative),
                        ),
                      ],
                    ),
                  ],
                  if (_levels.isEmpty) ...[
                    const SizedBox(height: 32),
                    _buildNoLevelsCard(),
                  ] else ...[
                    const SizedBox(height: 20),
                    Expanded(
                      child: isWide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(width: 320, child: _buildTree()),
                                if (_panelMode != 'none') ...[
                                  const SizedBox(width: 16),
                                  Expanded(child: _buildFormPanel()),
                                ],
                              ],
                            )
                          : _panelMode == 'none'
                              ? _buildTree()
                              : _buildFormPanel(),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildNoLevelsCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.account_tree_outlined, size: 40, color: AppColors.textDisabled),
          SizedBox(height: 12),
          Text('No category levels configured.',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          SizedBox(height: 4),
          Text('Go to Setup → Category Level Setup to define your hierarchy first.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              textAlign: TextAlign.center),
        ],
      ),
    );
  }

  // ── Tree ────────────────────────────────────────────────────────────────────
  Widget _buildTree() {
    final parentIds = _childMap.keys.toSet();
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          if (parentIds.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: Wrap(
                children: [
                  TextButton.icon(
                    onPressed: () => setState(() => _expanded.addAll(parentIds)),
                    icon: const Icon(Icons.unfold_more, size: 14),
                    label: const Text('Expand All', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() => _expanded.clear()),
                    icon: const Icon(Icons.unfold_less, size: 14),
                    label: const Text('Collapse All', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textSecondary,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
          ],
          Expanded(
            child: _roots.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text('No categories yet. Click "Add" to start.',
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                          textAlign: TextAlign.center),
                    ),
                  )
                : Scrollbar(
                    controller: _treeScrollController,
                    thumbVisibility: true,
                    child: ListView.builder(
                      controller: _treeScrollController,
                      itemCount: _roots.length,
                      itemBuilder: (_, i) => _buildNode(_roots[i], 0),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildNode(ItemCategoryModel node, int depth) {
    final children = _childMap[node.id] ?? [];
    final hasKids  = children.isNotEmpty;
    final expanded = _expanded.contains(node.id);
    final isSelected = _editNode?.id == node.id;
    final canGoDeeper = node.levelNo < _maxLevel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: _canEdit ? () => _openEdit(node) : null,
          child: Container(
            color: isSelected
                ? ThemePresetConfig.all[ref.watch(themePresetProvider)]!.accent.withValues(alpha: 0.15)
                : Colors.transparent,
            padding: EdgeInsets.only(
              left: 12.0 + depth * 20.0,
              right: 8,
              top: 6,
              bottom: 6,
            ),
            child: Row(
              children: [
                // Expand/collapse toggle
                if (hasKids)
                  GestureDetector(
                    onTap: () => setState(() {
                      if (expanded) { _expanded.remove(node.id!); }
                      else { _expanded.add(node.id!); }
                    }),
                    child: Icon(
                      expanded ? Icons.expand_more : Icons.chevron_right,
                      size: 18,
                      color: AppColors.textSecondary,
                    ),
                  )
                else
                  const SizedBox(width: 18),
                const SizedBox(width: 4),
                // Level chip
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: _levelColor(node.levelNo).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'L${node.levelNo}',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: _levelColor(node.levelNo)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    node.categoryName,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                      color: node.isActive ? AppColors.textPrimary : AppColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // Add child button
                if (_canAdd && canGoDeeper &&
                    !(ref.read(sessionProvider)?.offlineMode ?? false))
                  Tooltip(
                    message: 'Add ${_levelLabel(node.levelNo + 1)}',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: _saving ? null : () => _openAdd(parent: node),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.add, size: 16, color: AppColors.textSecondary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (expanded)
          ...children.map((child) => _buildNode(child, depth + 1)),
      ],
    );
  }

  Color _levelColor(int levelNo) {
    const colors = [
      AppColors.primary,
      AppColors.secondary,
      Color(0xFF2E7D32),
      Color(0xFF6A1B9A),
    ];
    return colors[(levelNo - 1).clamp(0, 3)];
  }

  // ── Form Panel ──────────────────────────────────────────────────────────────

  Widget _formTitleBlock(bool isEdit) => Text(
      isEdit
          ? 'Edit ${_levelLabel(_formLevel ?? 1)}'
          : 'New ${_levelLabel(_formLevel ?? 1)}',
      style: const TextStyle(
          fontWeight: FontWeight.w600, fontSize: 15, color: AppColors.textPrimary));

  Widget _formCloseButton() => IconButton(
      icon: const Icon(Icons.close, size: 18),
      onPressed: _closePanel);

  Widget _formActionButtons(bool isEdit, bool offline) =>
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (isEdit && _canEdit && !offline)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.negative,
                side: const BorderSide(color: AppColors.negative)),
            onPressed: _saving ? null : () => _delete(_editNode!),
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Delete'),
          ),
        if ((isEdit ? _canEdit : _canAdd) && !offline)
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16, height: 16,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2))
                : Text(isEdit ? 'Update' : 'Save'),
          ),
      ]);

  Widget _buildFormPanel() {
    final isEdit  = _panelMode == 'edit';
    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    final mobile  = Responsive.isMobile(context);
    final isCompact = ref.watch(isCompactDensityProvider);
    final fieldStyle = SakalFieldCard.valueTextStyle(isCompact);
    InputDecoration bare({String? hint}) => hint == null
        ? SakalFieldCard.bareDecoration
        : SakalFieldCard.bareDecoration.copyWith(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled, fontWeight: FontWeight.normal),
          );

    // Parent options for the selected level
    final parentLevel = (_formLevel ?? 1) - 1;
    final parentOptions = parentLevel > 0
        ? _flat.where((c) => c.levelNo == parentLevel).toList()
        : <ItemCategoryModel>[];

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Panel header — title + primary actions top-right, per the
          // app-wide "actions live next to the title" convention.
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: mobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(child: _formTitleBlock(isEdit)),
                        _formCloseButton(),
                      ]),
                      const SizedBox(height: 10),
                      _formActionButtons(isEdit, offline),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: _formTitleBlock(isEdit)),
                      _formActionButtons(isEdit, offline),
                      const SizedBox(width: 8),
                      _formCloseButton(),
                    ],
                  ),
          ),

          // Form body
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Level selector (only for Add; locked on Edit)
                    if (!isEdit) ...[
                      SakalFieldCard(
                        label: 'Level',
                        required: true,
                        editable: true,
                        child: DropdownButtonFormField<int>(
                          initialValue: _formLevel,
                          isExpanded: true, isDense: true, itemHeight: null,
                          style: fieldStyle,
                          decoration: bare(),
                          items: _levels.map((l) => DropdownMenuItem(
                            value: l.levelNo,
                            child: Text('${l.levelNo} — ${l.levelLabel}', overflow: TextOverflow.ellipsis),
                          )).toList(),
                          onChanged: (v) => setState(() {
                            _formLevel    = v;
                            _formParentId = null;
                          }),
                          validator: (v) => v == null ? 'Select a level' : null,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ] else ...[
                      // Level shown read-only, colored chip preserved inside
                      // the field-card shell for at-a-glance level identity.
                      SakalFieldCard(
                        label: 'Level',
                        editable: false,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: _levelColor(_formLevel ?? 1).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'L$_formLevel — ${_levelLabel(_formLevel ?? 1)}',
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _levelColor(_formLevel ?? 1),
                                fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Parent selector (hidden for Level 1)
                    if ((_formLevel ?? 1) > 1) ...[
                      SakalFieldCard(
                        label: 'Parent ${_levelLabel((_formLevel ?? 2) - 1)}',
                        required: true,
                        editable: true,
                        child: DropdownButtonFormField<String>(
                          initialValue: _formParentId,
                          isExpanded: true, isDense: true, itemHeight: null,
                          style: fieldStyle,
                          decoration: bare(hint: 'Select parent…'),
                          items: parentOptions.map((p) => DropdownMenuItem(
                            value: p.id,
                            child: Text(p.categoryName, overflow: TextOverflow.ellipsis),
                          )).toList(),
                          onChanged: (v) => setState(() => _formParentId = v),
                          validator: (v) => v == null ? 'Parent is required' : null,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Name
                    SakalFieldCard(
                      label: 'Name',
                      required: true,
                      editable: true,
                      child: TextFormField(
                        controller: _nameCtrl,
                        style: fieldStyle,
                        decoration: bare(),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Name is required' : null,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Short name + Sort order
                    SakalFieldRow(isMobile: mobile, children: [
                      SakalFieldCard(
                        label: 'Short Name',
                        editable: true,
                        child: TextFormField(
                          controller: _shortCtrl,
                          style: fieldStyle,
                          decoration: bare(hint: 'Optional abbreviation'),
                        ),
                      ),
                      SakalFieldCard(
                        label: 'Sort Order',
                        editable: true,
                        numeric: true,
                        child: TextFormField(
                          controller: _sortCtrl,
                          textAlign: TextAlign.right,
                          style: fieldStyle,
                          decoration: bare(),
                          keyboardType: TextInputType.number,
                          validator: (v) =>
                              (v != null && v.isNotEmpty && int.tryParse(v) == null)
                                  ? 'Must be a number' : null,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 16),

                    // Is Active
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Active',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                      subtitle: const Text('Inactive categories are hidden on product forms',
                          style: TextStyle(fontSize: 11)),
                      value: _formActive,
                      activeThumbColor: AppColors.positive,
                      onChanged: (v) => setState(() => _formActive = v),
                    ),

                    // Dynamic flags
                    if (_flagTypes.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Divider(),
                      const SizedBox(height: 4),
                      const Text('Transaction Flags',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                              letterSpacing: 0.5)),
                      const SizedBox(height: 4),
                      ..._flagTypes.where((f) => f.isActive).map((ft) =>
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(ft.flagLabel,
                              style: const TextStyle(fontSize: 13)),
                          value: _formFlags[ft.flagKey] ?? ft.defaultValue,
                          activeThumbColor: AppColors.positive,
                          onChanged: (v) => setState(
                              () => _formFlags[ft.flagKey] = v),
                        ),
                      ),
                    ],

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
