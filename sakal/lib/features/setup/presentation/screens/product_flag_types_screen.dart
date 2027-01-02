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
import '../../../master/data/models/product_flag_type_model.dart';
import '../../../master/domain/repositories/item_categories_repository.dart';
import '../../../master/presentation/providers/item_categories_providers.dart';

part 'product_flag_types_phone.dart';

class ProductFlagTypesScreen extends ConsumerStatefulWidget {
  const ProductFlagTypesScreen({super.key});

  @override
  ConsumerState<ProductFlagTypesScreen> createState() => _ProductFlagTypesScreenState();
}

class _ProductFlagTypesScreenState extends ConsumerState<ProductFlagTypesScreen>
    with ScreenPermissionMixin<ProductFlagTypesScreen>, ScreenHeaderMixin<ProductFlagTypesScreen> {
  @override String get screenName => '/setup/product-flag-types';

  @override
  ScreenHeaderInfo buildScreenHeader() => Responsive.isMobile(context)
      ? ScreenHeaderInfo(title: 'Product flags', subtitle: '${_flags.length} flags', mobileBackgroundColor: pine)
      : ScreenHeaderInfo(
        title: 'Product Flag Types',
        subtitle: '${_flags.length} flags defined  ·  '
            'These appear as toggles on every category and product.',
      );

  List<ProductFlagTypeModel> _flags   = [];
  bool    _loading = true;
  bool    _saving  = false;
  String? _error;

  late ItemCategoriesRepository _repo;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  /// Standard flags this company does not have yet.
  List<Map<String, dynamic>> get _missingDefaults {
    final have = _flags.map((f) => f.flagKey).toSet();
    return ProductFlagTypeModel.defaults(clientId: '', companyId: '')
        .where((d) => !have.contains(d['flag_key']))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _repo = ref.read(itemCategoriesRepositoryProvider);
      _load();
    });
  }

  bool get _canAdd  => canAdd;
  bool get _canEdit => canEdit;

  Future<void> _load() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final flags = await _repo.getFlagTypes(
        clientId: session.clientId, companyId: session.companyId);
      if (mounted) setState(() => _flags = flags);
    } catch (e, st) {
      AppLogger.error('ProductFlagTypesLoad', e, st);
      if (mounted) setState(() => _error = ErrorPresenter.format(e, action: 'load the product flags'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadDefaults() async {
    final session = ref.read(sessionProvider)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Load Default Flags'),
        content: Text(_missingDefaults.isEmpty
            ? 'All standard flags are already set up. Nothing will be added.'
            : 'This will add ${_missingDefaults.length} standard '
                '${_missingDefaults.length == 1 ? 'flag' : 'flags'}:\n'
                '${_missingDefaults.map((d) => '• ${d['flag_label']} (${d['default_value'] == true ? 'on' : 'off'} by default)').join('\n')}'
                '${_flags.isEmpty ? '' : '\n\nYour ${_flags.length} existing flags stay as they are.'}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),  child: const Text('Load')),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _saving = true);
    try {
      await _repo.loadDefaultFlags(
        clientId: session.clientId, companyId: session.companyId);
      await _load();
      if (mounted && Responsive.isMobile(context)) {
        showMasterSaved(context, 'Default flags loaded.');
      } else {
        _showMsg('Default flags loaded.');
      }
    } catch (e, st) {
      AppLogger.error('ProductFlagTypesDefaults', e, st);
      _showMsg(ErrorPresenter.format(e, action: 'load the default flags'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Problem with a flag key, or null.
  String? _keyProblem(String key, ProductFlagTypeModel? existing) {
    if (key.isEmpty) return 'Enter a flag key.';
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(key)) {
      return 'The flag key may use lowercase letters, numbers and _ only, starting with a letter.';
    }
    if (_flags.any((f) => f.flagKey == key && f.id != existing?.id)) return 'Flag key $key already exists.';
    return null;
  }

  /// Saves a flag; returns the problem, or null when saved.
  Future<String?> _saveFlag(ProductFlagTypeModel? existing,
      {required String key, required String label, required String description,
       required int sortOrder, required bool defaultValue, required bool active}) async {
    final session = ref.read(sessionProvider)!;
    setState(() => _saving = true);
    try {
      await _repo.saveFlagType({
        if (existing?.id != null) 'id': existing!.id,
        'client_id':     session.clientId,
        'company_id':    session.companyId,
        'flag_key':      key,
        'flag_label':    label,
        'default_value': defaultValue,
        if (description.isNotEmpty) 'description': description,
        'sort_order':    sortOrder,
        'is_active':     active,
      });
      await _load();
      return null;
    } catch (e, st) {
      AppLogger.error('ProductFlagTypesSave', e, st);
      return ErrorPresenter.format(e, action: 'save this flag');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openDialog({ProductFlagTypeModel? existing}) async {
    if (Responsive.isMobile(context)) return _openTouch(existing);
    final keyCtrl  = TextEditingController(text: existing?.flagKey   ?? '');
    final lblCtrl  = TextEditingController(text: existing?.flagLabel  ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final sortCtrl = TextEditingController(
        text: existing?.sortOrder.toString() ?? (_flags.length + 1).toString());
    bool defVal = existing?.defaultValue ?? true;
    bool active = existing?.isActive ?? true;
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(existing == null ? 'Add Flag Type' : 'Edit Flag Type'),
          content: ConstrainedBox(
            // A missing maxHeight let this dialog grow arbitrarily tall on
            // a short viewport; the Spacer() fix below is the real cause
            // of the reported "weird big popup" (an invalid ParentDataWidget
            // use inside AlertDialog.actions, which lays out via OverflowBar
            // since Flutter 3, not Row/Flex), but both were real gaps.
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 600),
            child: SingleChildScrollView(
              child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Flag key — locked on edit
                  TextFormField(
                    controller: keyCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: 'Flag Key *',
                      hintText: 'e.g. is_saleable  (no spaces, snake_case)',
                      helperText: 'Used in code — cannot change after creation',
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Required';
                      if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(v.trim())) {
                        return 'Lowercase letters, numbers and _ only';
                      }
                      if (_flags.any((f) => f.flagKey == v.trim() && f.id != existing?.id)) {
                        return 'Flag key already exists';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: lblCtrl,
                    decoration: const InputDecoration(labelText: 'Label *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      hintText: 'What does this flag mean?',
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: sortCtrl,
                          decoration: const InputDecoration(labelText: 'Sort Order'),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Default', style: TextStyle(fontSize: 12)),
                          Switch(
                            value: defVal,
                            onChanged: (v) => setS(() => defVal = v),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Active', style: TextStyle(fontSize: 12)),
                          Switch(
                            value: active,
                            onChanged: (v) => setS(() => active = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              ),
            ),
          ),
          actions: [
            // AlertDialog.actions lays out via OverflowBar (since Flutter
            // 3), not Row/Flex -- a bare Spacer() here (needs a Flex
            // ancestor) threw a ParentDataWidget layout error at runtime,
            // corrupting the dialog's rendering (the reported "weird big
            // popup"). A single Row as the one actions entry keeps the
            // same Delete-left / Cancel+Save-right layout while being
            // valid -- Spacer works fine inside ITS OWN Row.
            Row(children: [
              if (existing != null)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: AppColors.negative),
                  onPressed: () => Navigator.pop(ctx, null),
                  child: const Text('Delete'),
                ),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(ctx, true);
                },
                child: const Text('Save'),
              ),
            ]),
          ],
        ),
      ),
    );

    if (saved == null && existing != null) {
      await _delete(existing);
      return;
    }
    if (saved != true) return;
    final problem = await _saveFlag(existing,
        key: keyCtrl.text.trim(), label: lblCtrl.text.trim(), description: descCtrl.text.trim(),
        sortOrder: int.tryParse(sortCtrl.text) ?? 0, defaultValue: defVal, active: active);
    if (problem != null) _showMsg(problem);
  }

  Future<void> _delete(ProductFlagTypeModel flag) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Flag Type?'),
        content: Text(
            'Remove "${flag.flagLabel}" (${flag.flagKey})?\n\n'
            'Warning: this will not remove the flag from existing categories.'),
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
      await _repo.deleteFlagType(flag.id!);
      await _load();
    } catch (e, st) {
      AppLogger.error('ProductFlagTypesDelete', e, st);
      _showMsg(ErrorPresenter.format(e, action: 'delete this flag'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      showMasterProblem(context, 'Product flags', msg);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    // Title + subtitle live in the shared TopBar via ScreenHeaderMixin (see
    // CLAUDE.md's "Screen header" pattern). The action buttons below stay
    // in the body — this is a multi-button row (spinner + Load Defaults +
    // Add Flag can all show at once), which the pattern says must NOT move
    // into TopBar.actions.
    refreshScreenHeader();
    if (Responsive.isMobile(context)) return _FlagsPhone(this);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Action row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (_saving)
                        const Padding(
                          padding: EdgeInsets.only(right: 12),
                          child: SizedBox(
                              width: 18, height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                      if (_missingDefaults.isNotEmpty && _canAdd &&
                          !(ref.read(sessionProvider)?.offlineMode ?? false))
                        OutlinedButton.icon(
                          onPressed: _saving ? null : _loadDefaults,
                          icon: const Icon(Icons.download_outlined, size: 18),
                          label: const Text('Load Defaults'),
                        ),
                      if (_missingDefaults.isNotEmpty) const SizedBox(width: 8),
                      if (_canAdd &&
                          !(ref.read(sessionProvider)?.offlineMode ?? false))
                        FilledButton.icon(
                          onPressed: _saving ? null : () => _openDialog(),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add Flag'),
                        ),
                    ],
                  ),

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

                  const SizedBox(height: 20),

                  // Info card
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
                            'Each flag is a Yes/No toggle on categories and products. '
                            'Transaction screens use these to filter which products appear '
                            '(e.g. Sales Invoice shows only products where "Can be Sold" = Yes). '
                            'Adding a new flag requires no database migration.',
                            style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  if (_flags.isEmpty)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.toggle_on_outlined,
                                size: 40, color: AppColors.textDisabled),
                            const SizedBox(height: 12),
                            const Text('No flag types defined.',
                                style: TextStyle(color: AppColors.textSecondary)),
                            const SizedBox(height: 8),
                            if (!(ref.read(sessionProvider)?.offlineMode ?? false))
                              TextButton(
                                onPressed: _loadDefaults,
                                child: const Text('Load standard defaults'),
                              ),
                          ],
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: ListView.separated(
                          itemCount: _flags.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1, color: AppColors.border),
                          itemBuilder: (_, i) => _buildRow(_flags[i]),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildRow(ProductFlagTypeModel flag) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          flag.defaultValue ? 'ON' : 'OFF',
          style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: flag.defaultValue ? AppColors.positive : AppColors.textSecondary),
        ),
      ),
      title: Text(flag.flagLabel,
          style: TextStyle(
              fontWeight: FontWeight.w600,
              color: flag.isActive ? AppColors.textPrimary : AppColors.textSecondary)),
      subtitle: Text(
        flag.flagKey,
        style: const TextStyle(
            fontSize: 11,
            fontFamily: 'monospace',
            color: AppColors.textSecondary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!flag.isActive)
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text('Inactive',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            ),
          if (_canEdit && !(ref.read(sessionProvider)?.offlineMode ?? false))
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 18),
              tooltip: 'Edit',
              onPressed: _saving ? null : () => _openDialog(existing: flag),
            ),
        ],
      ),
    );
  }
}
