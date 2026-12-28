import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../data/user_location_access_helper.dart';
import '../widgets/location_access_picker.dart';

class UserLocationAccessScreen extends ConsumerStatefulWidget {
  const UserLocationAccessScreen({super.key});

  @override
  ConsumerState<UserLocationAccessScreen> createState() => _UserLocationAccessScreenState();
}

class _UserLocationAccessScreenState extends ConsumerState<UserLocationAccessScreen>
    with ScreenPermissionMixin<UserLocationAccessScreen>, ScreenHeaderMixin<UserLocationAccessScreen> {
  @override String get screenName => '/setup/user-location-access';

  @override
  ScreenHeaderInfo buildScreenHeader() {
    // Desktop: Save in the TopBar once a user is picked; phones keep it in
    // the body below the location list.
    final offline = ref.read(sessionProvider)?.offlineMode ?? false;
    final showSave = _userId != null && !_loadingAccess && !Responsive.isMobile(context);
    return ScreenHeaderInfo(
      title: 'User Location Access',
      subtitle: 'Restrict which locations a user can work at, and mark their default location.',
      actions: showSave
          ? [
              SakalHeaderActionButton(
                label: 'Save', icon: Icons.save_outlined, kind: SakalActionKind.save,
                loading: _saving, onPressed: (_saving || !canEdit || offline) ? null : _save,
              ),
            ]
          : const [],
    );
  }

  List<Map<String, dynamic>> _users     = [];
  List<Map<String, dynamic>> _locations = [];
  bool    _loading = true;
  bool    _loadingAccess = false;
  bool    _saving  = false;
  String? _error;

  String?      _userId;
  Set<String>  _selectedLocationIds = {};
  String?      _defaultLocationId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        DioClient.instance.get('/rim_users', queryParameters: {
          'client_id':  'eq.${session.clientId}',
          'company_id': 'eq.${session.companyId}',
          'is_deleted': 'eq.false',
          'select':     'id,full_name',
          'order':      'full_name.asc',
        }),
        DioClient.instance.get('/ric_locations', queryParameters: {
          'client_id':  'eq.${session.clientId}',
          'company_id': 'eq.${session.companyId}',
          'is_deleted': 'eq.false',
          'is_active':  'eq.true',
          'select':     'id,location_name',
          'order':      'location_name.asc',
        }),
      ]);
      if (mounted) {
        setState(() {
          _users     = List<Map<String, dynamic>>.from(results[0].data as List);
          _locations = List<Map<String, dynamic>>.from(results[1].data as List);
          _loading   = false;
        });
      }
    } on DioException {
      if (mounted) setState(() { _loading = false; _error = 'Could not load users or locations.'; });
    }
  }

  String _userDisplay(Map<String, dynamic> u) => u['full_name'] as String? ?? '';

  Future<void> _selectUser(String? userId) async {
    setState(() {
      _userId = userId;
      _selectedLocationIds = {};
      _defaultLocationId   = null;
    });
    if (userId == null) return;
    final session = ref.read(sessionProvider)!;
    setState(() => _loadingAccess = true);
    try {
      final result = await UserLocationAccessHelper.getForUser(
        clientId: session.clientId, companyId: session.companyId, userId: userId,
      );
      if (mounted) {
        setState(() {
          _selectedLocationIds = result['selected'] as Set<String>;
          _defaultLocationId   = result['default'] as String?;
          _loadingAccess = false;
        });
      }
    } on DioException {
      if (mounted) {
        setState(() { _loadingAccess = false; });
        _showMsg('Could not load location access for this user.', color: AppColors.negative);
      }
    }
  }

  Future<void> _save() async {
    if (_userId == null) return;
    final session = ref.read(sessionProvider)!;
    setState(() => _saving = true);
    try {
      await UserLocationAccessHelper.save(
        clientId: session.clientId,
        companyId: session.companyId,
        userId: _userId!,
        selectedLocationIds: _selectedLocationIds,
        defaultLocationId: _defaultLocationId,
        updatedBy: session.userId,
      );
      if (mounted) _showMsg('Location access saved.', color: AppColors.positive);
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] as String? ?? 'Save failed. Please try again.';
      _showMsg(msg, color: AppColors.negative);
    } catch (e) {
      _showMsg('Unexpected error: $e', color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMsg(String msg, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Title + subtitle live in the shared TopBar via ScreenHeaderMixin (see
    // CLAUDE.md's "Screen header" pattern) — not rendered here as body
    // content.
    refreshScreenHeader();

    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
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
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: AppColors.negative, size: 18),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.negative))),
                      TextButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Builder(builder: (context) {
                              final selectedRows = _users.where((u) => u['id'] == _userId).toList();
                              final selectedDisplay = selectedRows.isNotEmpty ? _userDisplay(selectedRows.first) : '';
                              return SakalAutocomplete<Map<String, dynamic>>(
                                key: ValueKey(_userId),
                                initialValue: TextEditingValue(text: selectedDisplay),
                                displayStringForOption: _userDisplay,
                                optionsBuilder: (v) {
                                  final q = v.text.toLowerCase().trim();
                                  return q.isEmpty
                                      ? _users
                                      : _users.where((u) => _userDisplay(u).toLowerCase().contains(q));
                                },
                                onSelected: (u) => _selectUser(u['id'] as String),
                                onChanged: (v) {
                                  if (v.isEmpty && _userId != null) _selectUser(null);
                                },
                                enabled: canEdit && !offline,
                                decoration: const InputDecoration(
                                  labelText: 'Select User',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                              );
                            }),
                            const SizedBox(height: 16),

                            if (_userId != null) ...[
                              const Text('Assigned Locations',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                              const SizedBox(height: 6),
                              _loadingAccess
                                  ? const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 20),
                                      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                                    )
                                  : LocationAccessPicker(
                                      key: ValueKey(_userId),
                                      locations: _locations,
                                      initialSelected: _selectedLocationIds,
                                      initialDefault: _defaultLocationId,
                                      onChanged: (selected, defaultId) => setState(() {
                                        _selectedLocationIds = selected;
                                        _defaultLocationId   = defaultId;
                                      }),
                                    ),
                              const SizedBox(height: 20),

                              if (Responsive.isMobile(context)) Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  SizedBox(
                                    width: 140,
                                    child: ElevatedButton(
                                      onPressed: (_saving || !canEdit || offline) ? null : _save,
                                      child: _saving
                                          ? const SizedBox(
                                              height: 18, width: 18,
                                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                          : const Text('Save'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
