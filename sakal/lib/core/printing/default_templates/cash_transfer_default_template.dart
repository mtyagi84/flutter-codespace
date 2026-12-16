import '../print_models.dart';

/// Fallback templates for Cash Transfer and Cash Transfer Receipt (migration
/// 244) when a company has no ric_print_templates row of its own. Bindings
/// match `_buildPrintDocument()` in cash_transfer_entry_screen.dart /
/// cash_transfer_receipt_entry_screen.dart.
const cashTransferDefaultTemplate = PrintTemplate(
  documentType: 'CASH_TRANSFER',
  templateName: 'Default',
  paperProfile: PaperProfile.a4,
  isDefault: true,
  elements: [
    ..._letterhead,
    PrintElement(
      id: 'title_block', type: PrintElementType.block,
      x: 3, y: 1, w: 90, font: PrintFont(align: PrintAlign.right),
      lines: [
        PrintElement(id: 'title', type: PrintElementType.text, text: 'Cash Transfer',
            font: PrintFont(size: 16, bold: true, align: PrintAlign.right, colorHex: '#1B3A6B')),
        PrintElement(id: 'doc_no', type: PrintElementType.field, bind: 'header.doc_no', label: 'Transfer No: ',
            font: PrintFont(size: 10, bold: true, align: PrintAlign.right)),
        PrintElement(id: 'doc_date', type: PrintElementType.field, bind: 'header.doc_date', label: 'Date: ',
            font: PrintFont(size: 10, align: PrintAlign.right)),
      ],
    ),
    PrintElement(id: 'from', type: PrintElementType.field, bind: 'header.from_location', label: 'From: ',
        x: 1, y: 8, w: 90, font: PrintFont(size: 10)),
    PrintElement(id: 'to', type: PrintElementType.field, bind: 'header.to_location', label: 'To: ',
        x: 2, y: 8, w: 90, font: PrintFont(size: 10)),
    PrintElement(id: 'account', type: PrintElementType.field, bind: 'header.account', label: 'Paid From: ',
        x: 1, y: 9, w: 180, font: PrintFont(size: 10)),
    ..._body,
    PrintElement(id: 'prepared_by', type: PrintElementType.field, bind: 'signatures.prepared_by', label: 'Sent By: ',
        x: 1, y: 15, w: 90, font: PrintFont(size: 9, align: PrintAlign.center)),
    PrintElement(id: 'authorised_by', type: PrintElementType.field, bind: 'signatures.authorised_by', label: 'Authorised Signatory: ',
        x: 2, y: 15, w: 90, font: PrintFont(size: 9, align: PrintAlign.center)),
  ],
);

const cashTransferReceiptDefaultTemplate = PrintTemplate(
  documentType: 'CASH_TRANSFER_RECEIPT',
  templateName: 'Default',
  paperProfile: PaperProfile.a4,
  isDefault: true,
  elements: [
    ..._letterhead,
    PrintElement(
      id: 'title_block', type: PrintElementType.block,
      x: 3, y: 1, w: 90, font: PrintFont(align: PrintAlign.right),
      lines: [
        PrintElement(id: 'title', type: PrintElementType.text, text: 'Cash Transfer Receipt',
            font: PrintFont(size: 16, bold: true, align: PrintAlign.right, colorHex: '#1B3A6B')),
        PrintElement(id: 'doc_no', type: PrintElementType.field, bind: 'header.doc_no', label: 'Receipt No: ',
            font: PrintFont(size: 10, bold: true, align: PrintAlign.right)),
        PrintElement(id: 'doc_date', type: PrintElementType.field, bind: 'header.doc_date', label: 'Date: ',
            font: PrintFont(size: 10, align: PrintAlign.right)),
      ],
    ),
    PrintElement(id: 'source', type: PrintElementType.field, bind: 'header.source_transfer_no', label: 'Against Transfer: ',
        x: 1, y: 7, w: 180, font: PrintFont(size: 10, bold: true)),
    PrintElement(id: 'from', type: PrintElementType.field, bind: 'header.from_location', label: 'From: ',
        x: 1, y: 8, w: 90, font: PrintFont(size: 10)),
    PrintElement(id: 'to', type: PrintElementType.field, bind: 'header.to_location', label: 'Received At: ',
        x: 2, y: 8, w: 90, font: PrintFont(size: 10)),
    PrintElement(id: 'account', type: PrintElementType.field, bind: 'header.account', label: 'Received Into: ',
        x: 1, y: 9, w: 180, font: PrintFont(size: 10)),
    ..._body,
    PrintElement(id: 'prepared_by', type: PrintElementType.field, bind: 'signatures.prepared_by', label: 'Received By: ',
        x: 1, y: 15, w: 90, font: PrintFont(size: 9, align: PrintAlign.center)),
    PrintElement(id: 'authorised_by', type: PrintElementType.field, bind: 'signatures.authorised_by', label: 'Authorised Signatory: ',
        x: 2, y: 15, w: 90, font: PrintFont(size: 9, align: PrintAlign.center)),
  ],
);

const _letterhead = [
  PrintElement(id: 'logo', type: PrintElementType.image, bind: 'company.logo', x: 1, y: 1, w: 35),
  PrintElement(
    id: 'company_block', type: PrintElementType.block,
    x: 2, y: 1, w: 140,
    lines: [
      PrintElement(id: 'company_name', type: PrintElementType.field, bind: 'company.company_name',
          font: PrintFont(size: 16, bold: true, colorHex: '#1B3A6B')),
      PrintElement(id: 'company_address', type: PrintElementType.field, bind: 'company.address',
          font: PrintFont(size: 9, colorHex: '#4A5568')),
      PrintElement(id: 'company_city', type: PrintElementType.field, bind: 'company.city_name',
          font: PrintFont(size: 9, colorHex: '#4A5568')),
    ],
  ),
  PrintElement(id: 'div1', type: PrintElementType.line, x: 1, y: 4, w: 180, h: 1.4, font: PrintFont(colorHex: '#1B3A6B')),
  PrintElement(
    id: 'draft_watermark', type: PrintElementType.watermark,
    text: 'DRAFT — NOT APPROVED', x: 1, y: 6, w: 180,
    showWhen: PrintCondition(field: 'header.status', notEquals: 'APPROVED'),
  ),
];

const _body = [
  PrintElement(id: 'div2', type: PrintElementType.line, x: 1, y: 10, w: 180),
  PrintElement(id: 'amount', type: PrintElementType.field, bind: 'header.amount_display', label: 'Amount: ',
      x: 1, y: 11, w: 180, font: PrintFont(size: 14, bold: true)),
  PrintElement(id: 'reference', type: PrintElementType.field, bind: 'header.reference_no', label: 'Reference: ',
      x: 1, y: 12, w: 180, font: PrintFont(size: 10)),
  PrintElement(id: 'remarks', type: PrintElementType.field, bind: 'header.remarks', label: 'Remarks: ',
      x: 1, y: 13, w: 180, font: PrintFont(size: 9)),
  PrintElement(id: 'div3', type: PrintElementType.line, x: 1, y: 14, w: 180, h: 1.4, font: PrintFont(colorHex: '#1B3A6B')),
  PrintElement(id: 'sig_line_1', type: PrintElementType.line, x: 1, y: 14.6, w: 90, h: 0.5),
  PrintElement(id: 'sig_line_2', type: PrintElementType.line, x: 2, y: 14.6, w: 90, h: 0.5),
];
