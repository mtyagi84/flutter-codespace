part of 'customer_master_screen.dart';

extension _CustomerPhoneActions on _CustomerMasterScreenState {
  void _edit(VoidCallback update) => _updatePhone(() {
        update();
        _dirty = true;
      });

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(title: 'Check customer', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  /// Leaves the form; unsaved changes are only dropped after asking.
  Future<void> _closeForm() async {
    if (_saving) return;
    if (_dirty) {
      final discard = await drawer<bool>(
          context,
          'Discard changes?',
          (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                const DocumentNote('The changes to this customer have not been saved.'),
                space,
                DocumentAction('Discard changes', () => Navigator.pop(c, true),
                    key: const Key('customer_discard'), icon: Icons.delete_outline),
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep editing')),
              ]));
      if (discard != true || !mounted) return;
    }
    _updatePhone(() {
      _selected = null;
      _isAdd = false;
      _dirty = false;
      _saveError = null;
    });
  }

  void _setTab(String? status) {
    _statusTab = status;
    // A status filter works on every customer, not just the first page.
    if (status != null && !_showAll) {
      _updatePhone(() => _showAll = true);
      _load();
    } else {
      _applyFilter();
    }
  }

  Future<T?> _choose<T extends Object>(List<T> rows, String title, String Function(T) label,
          {String Function(T)? detail}) =>
      _saving
          ? Future.value()
          : DocumentPicker<T>(rows: rows, title: title, label: label, detail: detail).pick(context);

  Future<void> _pickGroup() async {
    final g = await _choose<Map<String, dynamic>>(
        _groups, 'Parent group', (g) => '[${g['account_code']}] ${g['account_name']}');
    if (g == null || !mounted) return;
    _edit(() {
      _customerGroupId = g['id'] as String;
      _groupDisplay = '[${g['account_code']}] ${g['account_name']}';
    });
  }

  bool get _currencyLocked => !(_isAdd || _hasTransactions == false);

  Future<void> _pickCurrency() async {
    if (_currencyLocked) return;
    final c = await _choose<Map<String, dynamic>>(
        _currencies, 'Ledger currency', (c) => '${c['currency_id']} — ${c['currency_name']}');
    if (c != null && mounted) _edit(() => _currencyId = c['id'] as String);
  }

  Future<void> _pickPartyType() async {
    final t = await _choose<String>(_partyTypes, 'Party type', (t) => t);
    if (t != null && mounted) _edit(() => _partyType = t);
  }

  Future<void> _pickCountry() async {
    final active = _countries.where((c) => c['is_active'] as bool? ?? true).toList();
    final c = await _choose<Map<String, dynamic>>(active, 'Country', _countryDisplay);
    if (c == null || !mounted || c['id'] == _countryId) return;
    _dirty = true;
    _onCountryChanged(c['id'] as String);
  }

  Future<void> _pickDivision() async {
    if (_countryId == null) {
      await _problem('Choose the country first.');
      return;
    }
    final d = await _choose<Map<String, dynamic>>(
        [{'id': '', 'division_name': 'All states'}, ..._divisions], 'State / province',
        (d) => d['division_name'] as String);
    if (d == null || !mounted) return;
    final id = d['id'] == '' ? null : d['id'] as String;
    if (id == _divisionId) return;
    _dirty = true;
    _onDivisionChanged(id);
  }

  Future<void> _pickCity() async {
    if (_countryId == null) {
      await _problem('Choose the country first.');
      return;
    }
    if (_cities.isEmpty) {
      await _problem('No cities are set up for this country${_divisionId == null ? '' : ' and state'}. Add them under Setup → Cities.');
      return;
    }
    final c = await _choose<Map<String, dynamic>>(_cities, 'City', (c) => c['city_name'] as String);
    if (c != null && mounted) _edit(() => _cityId = c['id'] as String);
  }

  Future<void> _pickCategory() async {
    if (_categories.isEmpty) {
      await _problem('No customer categories are set up. Add them under Common Masters (Customer Category).');
      return;
    }
    final c = await _choose<Map<String, dynamic>>(
        [{'id': '', 'description': 'No category'}, ..._categories], 'Category', (c) => c['description'] as String);
    if (c != null && mounted) _edit(() => _category = c['id'] == '' ? null : c['id'] as String);
  }

  /// The phone's delivery-location form: a bottom sheet instead of a dialog.
  Future<void> _editLocation([Map<String, dynamic>? existing]) async {
    final name = TextEditingController(text: existing?['location_name'] as String? ?? '');
    final addr1 = TextEditingController(text: existing?['address_line1'] as String? ?? '');
    final addr2 = TextEditingController(text: existing?['address_line2'] as String? ?? '');
    final person = TextEditingController(text: existing?['contact_person'] as String? ?? '');
    final phone = TextEditingController(text: existing?['contact_phone'] as String? ?? '');
    var isDefault = existing?['is_default'] as bool? ?? _deliveryLocations.isEmpty;
    Widget input(String label, TextEditingController c, {Key? key, TextInputType? type}) => Padding(
        padding: const EdgeInsets.only(bottom: DocumentUi.md),
        child: TextField(
            key: key,
            controller: c,
            keyboardType: type,
            decoration: InputDecoration(
                labelText: label,
                border: DocumentUi.input,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                contentPadding: const EdgeInsets.all(DocumentUi.md))));
    final saved = await drawer<bool>(
        context,
        existing == null ? 'New delivery location' : 'Edit delivery location',
        (c) => StatefulBuilder(
            builder: (c, setSheet) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  input('Location name', name, key: const Key('customer_location_name')),
                  input('Address line 1', addr1),
                  input('Address line 2', addr2),
                  input('Contact person', person),
                  input('Contact phone', phone, type: TextInputType.phone),
                  SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const DocumentText('Default delivery location', bold: true),
                      value: isDefault,
                      onChanged: (v) => setSheet(() => isDefault = v)),
                  space,
                  DocumentAction('Save location', () => Navigator.pop(c, true),
                      key: const Key('customer_location_save'), icon: Icons.check),
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                ])));
    if (saved == true && mounted) {
      if (name.text.trim().isEmpty) {
        await _problem('Enter a location name; the delivery location was not saved.');
      } else {
        await _locationAction(
            () => _saveDeliveryLocation(
                id: existing?['id'] as String?,
                locationName: name.text.trim(),
                address1: addr1.text,
                address2: addr2.text,
                contactPerson: person.text,
                contactPhone: phone.text,
                isDefault: isDefault),
            'save this delivery location');
      }
    }
    for (final c in [name, addr1, addr2, person, phone]) {
      c.dispose();
    }
  }

  String _labelOf(List<Map<String, dynamic>> rows, String? id, String key) =>
      rows.where((r) => r['id'] == id).firstOrNull?[key] as String? ?? '';
}

class _CustomerPhone extends StatelessWidget {
  const _CustomerPhone({required this.page, required this.form});
  final _CustomerMasterScreenState page;
  final bool form;

  @override
  Widget build(BuildContext context) => PopScope(
      // Back closes the open customer before it leaves the screen.
      canPop: !form,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) page._closeForm();
      },
      child: DocumentWorkspace(child: form ? _CustomerForm(page) : _CustomerList(page)));
}

class _CustomerList extends StatelessWidget {
  const _CustomerList(this.page);
  final _CustomerMasterScreenState page;

  @override
  Widget build(BuildContext context) {
    final offline = page.ref.read(sessionProvider)?.offlineMode ?? false;
    final rows = page._filtered;
    final filtered = page._statusTab != null || page._searchCtrl.text.trim().isNotEmpty;
    final more = !page._showAll && page._totalCount > page._customers.length;
    final Widget content;
    if (page._loading) {
      content = const DocumentLoading();
    } else if (page._error != null) {
      content = DocumentLoadProblem(page._error!, page._load);
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: DocumentResults<Map<String, dynamic>>(
          rows: rows,
          summary: more
              ? '${page._customers.length} of ${page._totalCount} customers shown'
              : "${rows.length} ${rows.length == 1 ? 'customer' : 'customers'}",
          empty: filtered ? 'No matching customers' : 'No customers yet',
          emptyIcon: Icons.people_outline,
          refresh: page._load,
          clear: !filtered
              ? null
              : () {
                  page._searchCtrl.clear();
                  page._setTab(null);
                },
          item: (row) => _CustomerCard(page, row),
        )),
        if (more)
          Padding(
              padding: DocumentUi.inset.copyWith(bottom: DocumentUi.md),
              child: DocumentAction('Show all ${page._totalCount} customers', () {
                page._updatePhone(() => page._showAll = true);
                page._load();
              }, key: const Key('customer_show_all'))),
      ]);
    }
    return MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('customer_search'), hint: 'Name, code, phone or contact', search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._statusTab,
          labels: const {null: 'All', 'ACTIVE': 'Active', 'INACTIVE': 'Inactive'},
          change: page._loading ? null : page._setTab),
      newKey: const Key('new_customer'),
      newLabel: 'New customer',
      create: page.canAdd && !offline ? page._openAdd : null,
      content: content,
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard(this.page, this.row);
  final _CustomerMasterScreenState page;
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final name = row['account_name'] as String? ?? '';
    final inactive = !(row['is_active'] as bool? ?? true);
    final blocked = row['is_credit_blocked'] as bool? ?? false;
    final group = page._groupDisplayFor(row['parent_id'] as String?);
    final contact = [row['contact_person'] as String?, row['phone'] as String?]
        .where((s) => s != null && s.isNotEmpty)
        .join('  ·  ');
    return DocumentPanel(
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const DocumentMark(Icons.person_outline),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(name, bold: true, lines: 2, size: DocumentUi.title, color: inactive ? muted : ink),
            DocumentText(row['account_code'] as String? ?? '', color: muted, size: DocumentUi.label),
            if (contact.isNotEmpty) DocumentText(contact, color: muted, size: DocumentUi.label, lines: 2),
            if (group.isNotEmpty) DocumentText(group, color: muted, size: DocumentUi.label),
            if (inactive || blocked) ...[
              const SizedBox(height: DocumentUi.xs),
              Wrap(spacing: DocumentUi.xs, runSpacing: DocumentUi.xs, children: [
                if (inactive) const DocumentBadge('Inactive', fg: muted, bg: DocumentUi.faint),
                if (blocked) const DocumentBadge('Credit blocked', fg: DocumentUi.warning, bg: DocumentUi.warningBg),
              ]),
            ],
          ])),
          const Icon(Icons.chevron_right_rounded, color: muted),
        ]),
        key: ValueKey('customer_${row['id']}'),
        tap: () => page._openEdit(row));
  }
}

class _CustomerChoice extends StatelessWidget {
  const _CustomerChoice(this.label, this.value, this.tap,
      {super.key, this.empty = 'Select', this.note});
  final String label, value, empty;
  final String? note;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(DocumentUi.fieldRadius),
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Row(children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DocumentText(label, size: DocumentUi.label, color: muted),
              DocumentText(value.isEmpty ? (tap == null ? '—' : empty) : value,
                  bold: true, color: tap == null ? ink : green, lines: 3),
              if (note != null) DocumentText(note!, size: DocumentUi.label, color: muted),
            ])),
            if (tap != null) const Icon(Icons.expand_more, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _CustomerInput extends StatelessWidget {
  const _CustomerInput(this.page, this.label, this.controller,
      {super.key, this.type = TextInputType.text, this.required = false});
  final _CustomerMasterScreenState page;
  final String label;
  final TextEditingController controller;
  final TextInputType type;
  final bool required;
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        keyboardType: type,
        textInputAction: TextInputAction.next,
        onChanged: (_) => page._dirty = true,
        decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            border: DocumentUi.input,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            contentPadding: const EdgeInsets.all(DocumentUi.md)),
      );
}

/// Two fields side by side when there is room, otherwise stacked.
class _CustomerPair extends StatelessWidget {
  const _CustomerPair(this.fields);
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = fields.length == 2 && half >= MediaQuery.textScalerOf(context).scale(DocumentUi.target * 2);
        return Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.md, children: [
          for (final field in fields) SizedBox(width: pair ? half : box.maxWidth, child: field),
        ]);
      });
}

class _CustomerForm extends StatelessWidget {
  const _CustomerForm(this.page);
  final _CustomerMasterScreenState page;

  @override
  Widget build(BuildContext context) {
    final add = page._isAdd;
    final row = page._selected;
    final save = add ? page.canAdd : page.canEdit;
    final currency = page._labelOf(page._currencies, page._currencyId, 'currency_id');
    final currencyName = page._labelOf(page._currencies, page._currencyId, 'currency_name');
    final country = page._countries.where((c) => c['id'] == page._countryId).firstOrNull;
    final String? currencyNote;
    if (add) {
      currencyNote = null;
    } else if (page._hasTransactions == null) {
      currencyNote = 'Checking for posted transactions…';
    } else if (page._hasTransactions == true) {
      currencyNote = 'Locked: this customer already has posted transactions.';
    } else {
      currencyNote = null;
    }
    return SafeArea(
        top: false,
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: AbsorbPointer(
            absorbing: page._saving,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
              children: [
                DocumentPanel(
                    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (!add && row != null) ...[
                        DocumentPair('Account code', row['account_code'] as String? ?? ''),
                        space,
                      ],
                      _CustomerInput(page, 'Customer name', page._nameCtrl,
                          key: const Key('customer_name'), required: true),
                      space,
                      _CustomerChoice('Parent group', page._groupDisplay, page._pickGroup,
                          key: const Key('customer_group')),
                      const Divider(),
                      _CustomerChoice(
                          'Ledger currency',
                          currency.isEmpty ? '' : '$currency — $currencyName',
                          page._currencyLocked ? null : page._pickCurrency,
                          note: currencyNote,
                          key: const Key('customer_currency')),
                      if (!add)
                        SwitchListTile.adaptive(
                            key: const Key('customer_active'),
                            contentPadding: EdgeInsets.zero,
                            title: const DocumentText('Active', bold: true),
                            subtitle: const DocumentText(
                                'An inactive customer cannot be picked on new documents but stays in reports.',
                                color: muted,
                                size: DocumentUi.label),
                            value: page._isActive,
                            onChanged: (v) => page._edit(() => page._isActive = v)),
                    ]),
                    color: mint,
                    outline: false),
                space,
                _CustomerBlock(
                    Icons.contact_phone_outlined,
                    'Contact',
                    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _CustomerChoice('Party type', page._partyType ?? '', page._pickPartyType, empty: 'Optional'),
                      space,
                      _CustomerPair([
                        _CustomerInput(page, 'Contact person', page._contactCtrl),
                        _CustomerInput(page, 'Phone', page._phoneCtrl,
                            type: TextInputType.phone, key: const Key('customer_phone')),
                      ]),
                      space,
                      _CustomerInput(page, 'Email', page._emailCtrl,
                          type: TextInputType.emailAddress, key: const Key('customer_email')),
                    ])),
                space,
                _CustomerBlock(
                    Icons.place_outlined,
                    'Address',
                    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _CustomerInput(page, 'Address line 1', page._addr1Ctrl),
                      space,
                      _CustomerInput(page, 'Address line 2', page._addr2Ctrl),
                      space,
                      _CustomerChoice('Country', country == null ? '' : page._countryDisplay(country),
                          page._pickCountry,
                          empty: 'Optional', key: const Key('customer_country')),
                      _CustomerPair([
                        _CustomerChoice(
                            'State / province',
                            page._divisionId == null
                                ? (page._countryId == null ? '' : 'All states')
                                : page._labelOf(page._divisions, page._divisionId, 'division_name'),
                            page._pickDivision,
                            empty: 'Optional'),
                        _CustomerChoice('City', page._labelOf(page._cities, page._cityId, 'city_name'),
                            page._pickCity,
                            empty: 'Optional', key: const Key('customer_city')),
                      ]),
                    ])),
                space,
                _CustomerBlock(
                    Icons.request_quote_outlined,
                    'Tax and credit',
                    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _CustomerInput(page, 'Tax ID (TVA / TIN)', page._taxIdCtrl),
                      space,
                      _CustomerChoice('Category', page._labelOf(page._categories, page._category, 'description'),
                          page._pickCategory,
                          empty: 'Optional'),
                      space,
                      _CustomerPair([
                        _CustomerInput(page, 'Credit days', page._daysCtrl,
                            type: TextInputType.number, key: const Key('customer_credit_days')),
                        _CustomerInput(page, 'Credit limit', page._limitCtrl,
                            type: const TextInputType.numberWithOptions(decimal: true),
                            key: const Key('customer_credit_limit')),
                      ]),
                      SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const DocumentText('Credit blocked', bold: true),
                          subtitle: const DocumentText('No new credit sales for this customer.',
                              color: muted, size: DocumentUi.label),
                          value: page._creditBlocked,
                          onChanged: (v) => page._edit(() => page._creditBlocked = v)),
                    ])),
                if (!add) ...[space, _CustomerLocations(page)],
              ],
            ),
          )),
          DocumentBottom(Row(children: [
            Expanded(
                child: DocumentAction('Close', page._saving ? null : page._closeForm,
                    key: const Key('close_customer'), icon: Icons.close)),
            if (save) ...[
              gap,
              Expanded(
                  flex: 2,
                  child: DocumentAction(
                      page._saving ? 'Saving…' : (add ? 'Add customer' : 'Save'),
                      page._saving ? null : page._save,
                      key: const Key('save_customer'),
                      icon: Icons.save_outlined,
                      bright: true)),
            ],
          ])),
        ]));
  }
}

class _CustomerBlock extends StatelessWidget {
  const _CustomerBlock(this.icon, this.title, this.child);
  final IconData icon;
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => DocumentPanel(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(icon, color: green, size: DocumentUi.icon),
            gap,
            Expanded(child: DocumentText(title, bold: true)),
          ]),
          space,
          child,
        ],
      ));
}

class _CustomerLocations extends StatelessWidget {
  const _CustomerLocations(this.page);
  final _CustomerMasterScreenState page;
  @override
  Widget build(BuildContext context) {
    final edit = page.canEdit;
    return _CustomerBlock(
        Icons.local_shipping_outlined,
        'Delivery locations',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DocumentText('Ship-to addresses offered on sales deliveries. Saved straight away, separately from the customer.',
              color: muted, size: DocumentUi.label),
          space,
          if (page._deliveryLocations.isEmpty) const DocumentText('No delivery locations yet.', color: muted),
          for (final loc in page._deliveryLocations)
            Padding(
              padding: const EdgeInsets.only(bottom: DocumentUi.sm),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: DocumentUi.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    DocumentText(loc['location_name'] as String? ?? '', bold: true),
                    if (loc['is_default'] == true) const DocumentBadge('Default'),
                  ]),
                  if ((loc['address_line1'] as String? ?? '').isNotEmpty)
                    DocumentText(loc['address_line1'] as String, color: muted, size: DocumentUi.label),
                ])),
                if (edit) ...[
                  IconButton(
                      tooltip: 'Edit location',
                      icon: const Icon(Icons.edit_outlined, color: green),
                      onPressed: () => page._editLocation(loc)),
                  IconButton(
                      key: ValueKey('customer_location_delete_${loc['id']}'),
                      tooltip: 'Delete location',
                      icon: const Icon(Icons.delete_outline, color: DocumentUi.warning),
                      onPressed: () => page._confirmDeleteLocation(loc)),
                ],
              ]),
            ),
          if (edit)
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    key: const Key('customer_location_add'),
                    onPressed: () => page._editLocation(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add delivery location'))),
        ]));
  }
}
