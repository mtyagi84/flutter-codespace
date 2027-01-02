import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/master_touch.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../master/data/models/category_level_model.dart';
import '../../../master/domain/repositories/item_categories_repository.dart';
import '../../../master/presentation/providers/item_categories_providers.dart';

part 'category_levels_phone.dart';

class CategoryLevelsScreen extends ConsumerStatefulWidget {
  const CategoryLevelsScreen({super.key});

  @override
  ConsumerState<CategoryLevelsScreen> createState() => _CategoryLevelsScreenState();
}

class _CategoryLevelsScreenState extends ConsumerState<CategoryLevelsScreen>
    with ScreenPermissionMixin<CategoryLevelsScreen>, ScreenHeaderMixin<CategoryLevelsScreen> {
  @override String get screenName => '/setup/category-levels';

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final offline = ref.read(sessionProvider)?.offlineMode ?? false;
    if (Responsive.isMobile(context)) {
      return ScreenHeaderInfo(
          title: 'Category levels', subtitle: '${_levels.length} of 4 levels', mobileBackgroundColor: pine);
    }
    return ScreenHeaderInfo(
      title: 'Category Level Setup',
      subtitle: '${_levels.length} of 4 levels configured  ·  '
          'These labels appear on all product forms and reports.',
      actions: [
        if (_saving)
          const Padding(
            padding: EdgeInsets.only(right: 4),
            child: SizedBox(
                width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        if (_canAdd && _levels.length < 4 && !offline)
          FilledButton.icon(
            onPressed: _saving ? null : () => _openDialog(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add Level'),
          ),
      ],
    );
  }

  List<CategoryLevelModel> _levels = [];
  bool    _loading = true;
  bool    _saving  = false;
  String? _error;

  late ItemCategoriesRepository _repo;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _repo = ref.read(itemCategoriesRepositoryProvider);
      _load();
    });
  }

  // ── Permission helper (same pattern as every other screen) ─────────────────
  bool get _canAdd  => canAdd;
  bool get _canEdit => canEdit;

  Future<void> _load() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final levels = await _repo.getLevels(
        clientId:  session.clientId,
        companyId: session.companyId,
      );
      if (mounted) setState(() => _levels = levels);
    } catch (e, st) {
      AppLogger.error('CategoryLevelsLoad', e, st);
      if (mounted) setState(() => _error = ErrorPresenter.format(e, action: 'load the category levels'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _nextNo(CategoryLevelModel? existing) => existing == null
      ? (_levels.isEmpty ? 1 : _levels.map((l) => l.levelNo).reduce((a, b) => a > b ? a : b) + 1)
      : existing.levelNo;

  /// Saves a level; returns the problem, or null when saved.
  Future<String?> _saveLevel(CategoryLevelModel? existing, int levelNo, String label, bool mandatory) async {
    final session = ref.read(sessionProvider)!;
    setState(() => _saving = true);
    try {
      final payload = (existing?.copyWith(
            levelLabel: label,
            isMandatory: levelNo == 1 ? true : mandatory,
          ) ??
              CategoryLevelModel(
                clientId: session.clientId,
                companyId: session.companyId,
                levelNo: levelNo,
                levelLabel: label,
                isMandatory: levelNo == 1 ? true : mandatory,
                isActive: true,
              ))
          .toJson();
      await _repo.saveLevel(payload);
      await _load();
      return null;
    } catch (e, st) {
      AppLogger.error('CategoryLevelsSave', e, st);
      return ErrorPresenter.format(e, action: 'save this level');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openDialog({CategoryLevelModel? existing}) async {
    if (Responsive.isMobile(context)) return _openTouch(existing);
    final nextNo  = existing == null
        ? (_levels.isEmpty ? 1 : _levels.map((l) => l.levelNo).reduce((a,b) => a > b ? a : b) + 1)
        : existing.levelNo;

    if (existing == null && nextNo > 4) {
      _showMsg('Maximum 4 levels allowed.');
      return;
    }

    final labelCtrl = TextEditingController(text: existing?.levelLabel ?? '');
    bool mandatory  = existing?.isMandatory ?? (nextNo == 1);
    final formKey   = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(existing == null ? 'Add Level $nextNo' : 'Edit Level $nextNo'),
          content: SizedBox(
            width: 380,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: labelCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Level $nextNo Label',
                      hintText: nextNo == 1 ? 'e.g. Department' :
                                nextNo == 2 ? 'e.g. Category' :
                                nextNo == 3 ? 'e.g. Sub-Category' : 'e.g. Segment',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Label is required' : null,
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mandatory on product'),
                    subtitle: const Text('Product must have this level selected'),
                    value: mandatory,
                    onChanged: nextNo == 1
                        ? null  // Level 1 is always mandatory
                        : (v) => setS(() => mandatory = v),
                  ),
                  if (nextNo == 1)
                    const Padding(
                      padding: EdgeInsets.only(left: 4, top: 4),
                      child: Text('Level 1 is always mandatory.',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;
    final problem = await _saveLevel(existing, nextNo, labelCtrl.text.trim(), mandatory);
    if (problem != null) _showMsg(problem);
  }

  Future<void> _delete(CategoryLevelModel level) async {
    // Check if categories use this level
    final session = ref.read(sessionProvider)!;
    final List<dynamic> cats;
    try {
      cats = await _repo.getCategories(
        clientId:  session.clientId,
        companyId: session.companyId,
      );
    } catch (e, st) {
      AppLogger.error('CategoryLevelsDeleteCheck', e, st);
      _showMsg(ErrorPresenter.format(e, action: 'check this level before deleting it'));
      return;
    }
    if (cats.any((c) => c.levelNo == level.levelNo)) {
      _showMsg('Cannot delete — categories exist at Level ${level.levelNo}. Delete those first.');
      return;
    }

    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Level?'),
        content: Text('Remove "${level.levelLabel}" (Level ${level.levelNo})?'),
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
      await _repo.deleteLevel(level.id!);
      await _load();
    } catch (e, st) {
      AppLogger.error('CategoryLevelsDelete', e, st);
      _showMsg(ErrorPresenter.format(e, action: 'delete this level'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      showMasterProblem(context, 'Category levels', msg);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    // Title/subtitle/Add-Level action live in the shared TopBar via
    // ScreenHeaderMixin — call every build so it tracks current state.
    refreshScreenHeader();
    if (Responsive.isMobile(context)) return _LevelsPhone(this);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          // No scroll wrapper previously — with 4 level cards added, the
          // Column's content simply ran past the bottom of the screen
          // ("BOTTOM OVERFLOWED BY 19 PIXELS" on the 4th card).
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (ref.read(sessionProvider)?.offlineMode == true)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: OfflineBanner(),
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Icon(Icons.error_outline, size: 16, color: AppColors.negative),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(_error!,
                              style: const TextStyle(color: AppColors.negative)),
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

                  const SizedBox(height: 24),

                  // Explanation card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 18, color: AppColors.primary),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Define up to 4 levels for your item hierarchy. '
                            'Labels are company-specific — one company can use "Department / Category / Sub-Category", '
                            'another can use "Group / Sub-Group / Type". '
                            'Level 1 is always required.',
                            style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Level cards
                  if (_levels.isEmpty)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.account_tree_outlined,
                                size: 40, color: AppColors.textDisabled),
                            const SizedBox(height: 12),
                            const Text('No levels configured yet.',
                                style: TextStyle(color: AppColors.textSecondary)),
                            const SizedBox(height: 8),
                            if (_canAdd &&
                                !(ref.read(sessionProvider)?.offlineMode ?? false))
                              TextButton(
                                onPressed: () => _openDialog(),
                                child: const Text('Add your first level'),
                              ),
                          ],
                        ),
                      ),
                    )
                  else
                    ...List.generate(_levels.length, (i) => _buildLevelCard(_levels[i], i)),
                ],
              ),
            ),
    );
  }

  Widget _buildLevelCard(CategoryLevelModel level, int index) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text('${level.levelNo}',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
        ),
        title: Text(level.levelLabel,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        subtitle: Text(
          level.isMandatory ? 'Mandatory on product' : 'Optional on product',
          style: TextStyle(
              fontSize: 12,
              color: level.isMandatory ? AppColors.positive : AppColors.textSecondary),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!level.isActive)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.textSecondary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('Inactive',
                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              ),
            if (_canEdit && !(ref.read(sessionProvider)?.offlineMode ?? false))
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Edit',
                onPressed: _saving ? null : () => _openDialog(existing: level),
              ),
            if (_canEdit && !(ref.read(sessionProvider)?.offlineMode ?? false))
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.negative),
                tooltip: 'Delete',
                onPressed: _saving ? null : () => _delete(level),
              ),
          ],
        ),
      ),
    );
  }
}
