part of 'product_entry_screen.dart';

/// Sections that start open on a phone: what every product needs.
const _essentialSections = {'Basic Details', 'UOM & Tracking'};

/// Opens every section, e.g. after a save found a missing required field.
class _OpenAllSections extends InheritedWidget {
  const _OpenAllSections({required this.open, required super.child});
  final bool open;
  @override
  bool updateShouldNotify(_OpenAllSections old) => old.open != open;
}

class _ProductPhone extends StatelessWidget {
  const _ProductPhone(this.page, {required this.canSave});
  final _ProductEntryScreenState page;
  final bool canSave;

  Future<void> _leave(BuildContext context) async {
    if (page._saving) return;
    if (page._dirty && !await confirmMasterDiscard(context, 'this product')) return;
    if (!page.mounted) return;
    page._updatePhone(() => page._dirty = false);
    // Wait for PopScope to see the clean form before popping.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (page.mounted) Navigator.of(page.context).maybePop();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (page._loadingRefs || page._loadingProd) return const DocumentLoading();
    final session = page.ref.watch(sessionProvider)!;
    final offline = session.offlineMode;
    return PopScope(
        canPop: !page._dirty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leave(context);
        },
        child: DocumentWorkspace(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: AbsorbPointer(
                  absorbing: page._saving,
                  child: ListView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
                      children: [
                        Form(
                          key: page._formKey,
                          onChanged: () => page._dirty = true,
                          child: _OpenAllSections(
                            open: page._openAllSections,
                            child: MasterColumn([
                              if (offline) const DocumentNote('Products can only be saved online.'),
                              if (page._error != null) DocumentNote(page._error!),
                              page._buildBasicDetails(session),
                              page._buildIdentifiers(session),
                              page._buildClassification(),
                              page._buildUomTracking(),
                              page._buildCosting(),
                              page._buildTaxation(),
                              page._buildDimensions(),
                              page._buildUomLevels(canSave),
                              page._buildFlags(),
                              page._buildImages(canSave),
                            ]),
                          ),
                        ),
                      ]))),
          DocumentBottom(Row(children: [
            Expanded(
                child: DocumentAction('Close', page._saving ? null : () => _leave(context),
                    key: const Key('product_close'), icon: Icons.close)),
            if (canSave) ...[
              gap,
              Expanded(
                  flex: 2,
                  child: DocumentAction(page._saving ? 'Saving…' : 'Save product', page._saving ? null : page._save,
                      key: const Key('master-save'), icon: Icons.save_outlined, bright: true)),
            ],
          ])),
        ])));
  }
}

/// A product form section on a phone: a titled panel that folds away.
class _PhoneSection extends StatefulWidget {
  const _PhoneSection({required this.title, required this.icon, required this.children, this.subtitle});
  final String title;
  final IconData icon;
  final String? subtitle;
  final List<Widget> children;
  @override
  State<_PhoneSection> createState() => _PhoneSectionState();
}

class _PhoneSectionState extends State<_PhoneSection> {
  late bool _open = _essentialSections.contains(widget.title);

  @override
  Widget build(BuildContext context) {
    final forced = context.dependOnInheritedWidgetOfExactType<_OpenAllSections>()?.open ?? false;
    final open = _open || forced;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        key: ValueKey('product_section_${widget.title}'),
        onTap: () => setState(() => _open = !open),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Row(children: [
            Icon(widget.icon, color: green, size: DocumentUi.icon),
            gap,
            Expanded(child: DocumentText(widget.title, bold: true, lines: 2)),
            Icon(open ? Icons.expand_less : Icons.expand_more, color: muted),
          ]),
        ),
      ),
      if (widget.subtitle != null && open) DocumentText(widget.subtitle!, color: muted, size: DocumentUi.label),
      // Folded fields stay mounted, so the form still validates them.
      Visibility(
        visible: open,
        maintainState: true,
        child: Padding(
          padding: const EdgeInsets.only(top: DocumentUi.md),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children),
        ),
      ),
    ]));
  }
}
