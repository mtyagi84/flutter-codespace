import 'package:flutter/material.dart';
import 'mobile_document_widgets.dart';

/// The caller supplies the rows already allowed by its repository.
/// Selection returns those same rows, in their original order.
class DocumentPicker<T extends Object> extends StatefulWidget {
  const DocumentPicker(
      {super.key,
      required this.rows,
      required this.title,
      required this.label,
      this.detail,
      this.matches,
      this.multiple = false})
      : lookup = null,
        initialQuery = '';

  const DocumentPicker.lookup(
      {super.key, required this.title, required this.lookup, required this.initialQuery, required this.label})
      : rows = const [],
        multiple = false,
        matches = null,
        detail = null;
  final AutocompleteOptionsBuilder<T>? lookup;
  final String initialQuery;
  final List<T> rows;
  final String title;
  final String Function(T) label;
  final String Function(T)? detail;
  final bool multiple;
  final bool Function(T, String)? matches;

  Future<List<T>?> open(BuildContext context) {
    FocusManager.instance.primaryFocus?.unfocus();
    return showModalBottomSheet<List<T>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(DocumentUi.sheetRadius))),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(top: false, child: this),
      ),
    );
  }

  Future<T?> pick(BuildContext context) async => (await open(context))?.firstOrNull;

  @override
  State<DocumentPicker<T>> createState() => _DocumentPickerState<T>();
}

class _DocumentPickerState<T extends Object> extends State<DocumentPicker<T>> {
  final _chosen = <int>{};
  String _search = '';
  int _request = 0;
  bool _loading = false, _failed = false;
  List<T> _results = [];
  late final _controller = TextEditingController(text: widget.initialQuery);
  List<T> get _items => widget.lookup == null ? widget.rows : _results;

  @override
  void initState() {
    super.initState();
    if (widget.lookup != null) _query(widget.initialQuery);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _query(String value) async {
    final search = widget.lookup;
    if (search == null) {
      setState(() => _search = value.trim().toLowerCase());
      return;
    }
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
      _results = [];
    });
    try {
      final results = await search(TextEditingValue(text: value));
      if (mounted && request == _request) {
        setState(() {
          _results = results.toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  bool _matches(T row) =>
      _search.isEmpty ||
      (widget.matches?.call(row, _search) ?? false) ||
      widget.label(row).toLowerCase().contains(_search) ||
      (widget.detail?.call(row) ?? '').toLowerCase().contains(_search);

  void _choose(int index) {
    if (!widget.multiple) {
      Navigator.pop(context, <T>[_items[index]]);
    } else {
      setState(() {
        if (!_chosen.remove(index)) _chosen.add(index);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final entry in _items.indexed)
        if (_matches(entry.$2)) entry
    ];
    return FractionallySizedBox(
        heightFactor: .90,
        child: Padding(
          padding: DocumentUi.inset,
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                  child: Column(children: [
                Row(children: [
                  Expanded(child: DocumentText(widget.title, bold: true, size: DocumentUi.heading)),
                  IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: ink)),
                ]),
                _PickerSearch(controller: _controller, autofocus: widget.lookup != null, search: _query),
                if (widget.multiple)
                  Padding(
                      padding: const EdgeInsets.only(top: DocumentUi.sm),
                      child: SizedBox(
                          width: double.infinity,
                          child: DocumentAction(
                              'Add Selected',
                              _chosen.isEmpty
                                  ? null
                                  : () => Navigator.pop(context, [
                                        for (final row in widget.rows.indexed)
                                          if (_chosen.contains(row.$1)) row.$2,
                                      ]),
                              icon: Icons.add))),
                space,
                if (_loading)
                  const LinearProgressIndicator(color: green)
                else if (_failed)
                  TextButton(
                      onPressed: () => _query(_controller.text),
                      child: const Text('Couldn’t load results. Retry'))
                else if (rows.isEmpty)
                  const DocumentText('No matches found', color: muted),
              ])),
              SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final (index, item) = rows[i];
                    return _PickerRow(
                        label: widget.label(item),
                        detail: widget.detail?.call(item),
                        checked: widget.multiple ? _chosen.contains(index) : null,
                        select: () => _choose(index));
                  }),
            ],
          ),
        ));
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({required this.label, required this.detail, required this.checked, required this.select});
  final String label;
  final String? detail;
  final bool? checked;
  final VoidCallback select;
  @override
  Widget build(BuildContext context) => Column(children: [
        ListTile(
          onTap: select,
          contentPadding: EdgeInsets.zero,
          title: DocumentText(label, bold: true),
          subtitle: detail == null ? null : DocumentText(detail!, color: muted),
          trailing: checked == null
              ? const Icon(Icons.chevron_right, color: muted)
              : Checkbox(value: checked, activeColor: green, onChanged: (_) => select()),
        ),
        const Divider(color: border, height: 1),
      ]);
}

class _PickerSearch extends StatelessWidget {
  const _PickerSearch({required this.controller, required this.autofocus, required this.search});
  final TextEditingController controller;
  final bool autofocus;
  final ValueChanged<String> search;
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: search,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search',
          prefixIcon: const Icon(Icons.search, color: green),
          filled: true,
          fillColor: DocumentUi.canvas,
          border: DocumentUi.input,
          enabledBorder: DocumentUi.input,
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    controller.clear();
                    search('');
                  },
                  icon: const Icon(Icons.close, color: muted)),
        ),
      );
}
