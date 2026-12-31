part of 'department_consumption_area_screen.dart';

extension _AreaPhoneActions on _DepartmentConsumptionAreaScreenState {
  Future<void> _pickDepartment() async {
    if (_saving) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _departments,
        title: 'Department',
        label: (d) => d['description'] as String).pick(context);
    if (mounted && result != null) {
      await _onDepartmentChanged(result['id'] as String);
    }
  }

  Future<void> _pickArea(_LinkRow row) async {
    if (_saving || row.id != null) return;
    final options = _areaOptionsFor(row);
    if (options.isEmpty) {
      _showSnack('Every consumption area is already linked to a department.',
          color: AppColors.negative);
      return;
    }
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: options,
        title: 'Consumption area',
        label: (a) => a['description'] as String).pick(context);
    if (mounted && result != null) {
      _updateArea(() {
        row.consumptionAreaId = result['id'] as String;
        _dirty = true;
      });
    }
  }

  Future<void> _pickAccount(_LinkRow row) async {
    if (_saving) return;
    final List<Map<String, dynamic>> accounts;
    try {
      accounts = await ref.read(accountsProvider.future);
    } catch (e, st) {
      AppLogger.error('DepartmentConsumptionAreaAccounts', e, st);
      if (mounted) {
        _showSnack(ErrorPresenter.format(e, action: 'load accounts'),
            color: AppColors.negative);
      }
      return;
    }
    if (!mounted) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
            rows: accounts,
            title: 'Expense account',
            label: (a) => '[${a['account_code']}] ${a['account_name']}',
            detail: (a) {
              final parent = a['parent'];
              return parent is Map<String, dynamic>
                  ? parent['account_name'] as String? ?? ''
                  : '';
            })
        .pick(context);
    if (mounted && result != null) {
      _updateArea(() {
        row.accountId = result['id'] as String;
        row.accountDisplay =
            '[${result['account_code']}] ${result['account_name']}';
        _dirty = true;
      });
    }
  }

}

class _AreaPhone extends StatelessWidget {
  const _AreaPhone(
      {required this.page, required this.edit, required this.offline});
  final _DepartmentConsumptionAreaScreenState page;
  final bool edit, offline;

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (offline) {
      body = DocumentLoadProblem(
          'Consumption area setup needs a connection. Connect and try again.',
          page._init);
    } else if (page._loading) {
      body = const DocumentLoading();
    } else if (page._error != null) {
      body = DocumentLoadProblem(page._error!, page._init);
    } else if (page._departments.isEmpty) {
      body = const Padding(
          padding: DocumentUi.inset,
          child: Center(
              child: DocumentNote(
                  'Add department values in Common Masters first, then link their consumption areas here.')));
    } else {
      body = _AreaForm(page, edit);
    }
    final ready = !offline &&
        !page._loading &&
        page._error == null &&
        page._departments.isNotEmpty &&
        edit;
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(children: [
              Expanded(child: body),
              if (ready)
                DocumentBottom(Row(children: [
                  Expanded(
                      child: DocumentText(
                          page._dirty ? 'Not saved' : 'All saved',
                          bold: true,
                          color: page._dirty ? DocumentUi.amber : muted)),
                  gap,
                  Expanded(
                      flex: 2,
                      child: DocumentAction(
                          page._saving ? 'Saving…' : 'Save',
                          page._saving || !page._dirty ? null : page._saveAll,
                          key: const Key('save_areas'),
                          icon: Icons.save_outlined,
                          bright: true)),
                ])),
            ])));
  }
}

class _AreaForm extends StatelessWidget {
  const _AreaForm(this.page, this.edit);
  final _DepartmentConsumptionAreaScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final rows = page._rows.where((r) => !r.deleted).toList();
    return AbsorbPointer(
      absorbing: page._saving,
      child: ListView(
          padding: DocumentUi.inset
              .copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
          children: [
            DocumentPanel(
                _AreaChoice(
                    'Department',
                    page._departmentLabel(page._selectedDepartmentId),
                    page._pickDepartment,
                    key: const Key('area_department')),
                color: mint,
                outline: false),
            space,
            const DocumentNote(
                'Each consumption area belongs to one department and posts to one expense account.'),
            if (page._loadingRows) ...[
              space,
              const LinearProgressIndicator(),
            ] else ...[
              for (final (i, row) in rows.indexed) ...[
                space,
                DocumentPanel(
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            Expanded(
                                child: _AreaChoice(
                                    'Consumption area',
                                    page._areaLabel(row.consumptionAreaId),
                                    edit && row.id == null
                                        ? () => page._pickArea(row)
                                        : null,
                                    key: ValueKey('area_area_$i'))),
                            if (edit)
                              IconButton(
                                  tooltip: 'Remove',
                                  onPressed: () => page._removeRow(row),
                                  icon:
                                      const Icon(Icons.close, color: muted)),
                          ]),
                          const Divider(),
                          _AreaChoice('Expense account', row.accountDisplay,
                              edit ? () => page._pickAccount(row) : null,
                              key: ValueKey('area_account_$i')),
                        ]),
                    key: ObjectKey(row)),
              ],
              if (rows.isEmpty) ...[
                space,
                const DocumentText('No consumption areas linked yet.',
                    color: muted, align: TextAlign.center),
              ],
              if (edit)
                Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                        key: const Key('area_add'),
                        onPressed: page._addRow,
                        icon: const Icon(Icons.add),
                        label: const Text('Add consumption area'))),
            ],
          ]),
    );
  }
}

class _AreaChoice extends StatelessWidget {
  const _AreaChoice(this.label, this.value, this.tap, {super.key});
  final String label, value;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(DocumentUi.fieldRadius),
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Row(children: [
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(label, size: DocumentUi.label, color: muted),
                  DocumentText(
                      value.isEmpty ? (tap == null ? '—' : 'Select') : value,
                      bold: true,
                      color: tap == null ? ink : green,
                      lines: 3),
                ])),
            if (tap != null)
              const Icon(Icons.expand_more,
                  size: DocumentUi.smallIcon, color: green),
          ])));
}
