import 'package:flutter/material.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';

export '../../../../core/widgets/mobile_document_widgets.dart';
export '../../../../core/widgets/mobile_product_picker.dart';
export '../../../../core/utils/product_lookup.dart';

class InvoiceProductField extends StatelessWidget {
  const InvoiceProductField({super.key, required this.name, required this.pick});
  final String name;
  final VoidCallback pick;

  @override
  Widget build(BuildContext context) => SakalFieldCard(
        label: 'Product',
        editable: true,
        required: true,
        onTap: pick,
        height: DocumentUi.target + MediaQuery.textScalerOf(context).scale(DocumentUi.title),
        child: Row(children: [
          const Icon(Icons.search, color: green),
          gap,
          Expanded(child: DocumentText(name, bold: true, lines: 1)),
          const Icon(Icons.expand_more, color: muted),
        ]),
      );
}
