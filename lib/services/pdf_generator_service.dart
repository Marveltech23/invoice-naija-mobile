import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';

class PdfGeneratorService {
  /// Generates the raw PDF bytes for an invoice
  static Future<Uint8List> generateInvoicePdf({
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final pdf = pw.Document();

    pw.ImageProvider? logoImage;
    final logoUrl = invoice.businessLogoUrl ?? profile.logoUrl;
    if (logoUrl != null && logoUrl.isNotEmpty) {
      try {
        logoImage = await networkImage(logoUrl);
      } catch (_) {}
    }

    // Standard A4 page
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // -------------------------------------------------------------
              // 1. TOP HEADER: BUSINESS BRANDING & INVOICE META
              // -------------------------------------------------------------
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (logoImage != null) ...[
                        pw.Container(
                          width: 48,
                          height: 48,
                          margin: const pw.EdgeInsets.only(right: 12),
                          child: pw.ClipRRect(
                            horizontalRadius: 6,
                            verticalRadius: 6,
                            child: pw.Image(logoImage, fit: pw.BoxFit.cover),
                          ),
                        ),
                      ],
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            profile.businessName ?? 'Business Name',
                            style: pw.TextStyle(
                              fontSize: 18,
                              fontWeight: pw.FontWeight.bold,
                              color: PdfColor.fromHex('0F172A'),
                            ),
                          ),
                          if (profile.businessEmail != null) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              profile.businessEmail!,
                              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                            ),
                          ],
                          if (profile.businessPhone != null) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              profile.businessPhone!,
                              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                            ),
                          ],
                          if (profile.businessAddress != null) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              profile.businessAddress!,
                              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: pw.BoxDecoration(
                          color: PdfColor.fromHex('16A34A'),
                          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                        ),
                        child: pw.Text(
                          'INVOICE',
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Text(
                        invoice.invoiceNumber,
                        style: pw.TextStyle(
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('0F172A'),
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Date: ${AppConstants.formatDate(invoice.createdAt)}',
                        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                      ),
                      if (invoice.dueDate != null) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Due: ${AppConstants.formatDate(invoice.dueDate!)}',
                          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                        ),
                      ],
                    ],
                  ),
                ],
              ),

              pw.SizedBox(height: 24),
              pw.Divider(color: PdfColor.fromHex('E2E8F0'), thickness: 1),
              pw.SizedBox(height: 16),

              // -------------------------------------------------------------
              // 2. CLIENT "BILL TO" SECTION
              // -------------------------------------------------------------
              pw.Text(
                'BILL TO',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColor.fromHex('64748B'),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                invoice.customerName,
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColor.fromHex('0F172A'),
                ),
              ),
              if (invoice.customerPhone != null && invoice.customerPhone!.isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(
                  invoice.customerPhone!,
                  style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                ),
              ],
              if (invoice.customerAddress != null && invoice.customerAddress!.isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(
                  invoice.customerAddress!,
                  style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                ),
              ],

              pw.SizedBox(height: 24),

              // -------------------------------------------------------------
              // 3. LINE ITEMS TABLE
              // -------------------------------------------------------------
              pw.Table(
                border: pw.TableBorder(
                  bottom: pw.BorderSide(color: PdfColor.fromHex('E2E8F0'), width: 1),
                  horizontalInside: pw.BorderSide(color: PdfColor.fromHex('F1F5F9'), width: 0.8),
                ),
                columnWidths: {
                  0: const pw.FlexColumnWidth(5),
                  1: const pw.FlexColumnWidth(1.5),
                  2: const pw.FlexColumnWidth(2.5),
                  3: const pw.FlexColumnWidth(2.5),
                },
                children: [
                  // Table Header
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: PdfColor.fromHex('F8FAFC')),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(8),
                        child: pw.Text('DESCRIPTION',
                            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('475569'))),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(8),
                        child: pw.Text('QTY',
                            textAlign: pw.TextAlign.center,
                            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('475569'))),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(8),
                        child: pw.Text('UNIT PRICE (NGN)',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('475569'))),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(8),
                        child: pw.Text('TOTAL (NGN)',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('475569'))),
                      ),
                    ],
                  ),
                  // Items
                  ...invoice.items.map((item) {
                    return pw.TableRow(
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          child: pw.Text(item.description, style: const pw.TextStyle(fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          child: pw.Text('${item.quantity}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          child: pw.Text(AppConstants.formatNaira(item.unitPrice),
                              textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          child: pw.Text(AppConstants.formatNaira(item.total),
                              textAlign: pw.TextAlign.right,
                              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        ),
                      ],
                    );
                  }),
                ],
              ),

              pw.SizedBox(height: 16),

              // -------------------------------------------------------------
              // 4. SUMMARY & BANK DETAILS
              // -------------------------------------------------------------
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  // Bank Wire Instructions
                  pw.Expanded(
                    flex: 6,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (invoice.bankName != null || invoice.accountNumber != null) ...[
                          pw.Text(
                            'PAYMENT DETAILS',
                            style: pw.TextStyle(
                              fontSize: 9,
                              fontWeight: pw.FontWeight.bold,
                              color: PdfColor.fromHex('64748B'),
                            ),
                          ),
                          pw.SizedBox(height: 4),
                          if (invoice.bankName != null)
                            pw.Text('Bank: ${invoice.bankName}', style: const pw.TextStyle(fontSize: 9)),
                          if (invoice.accountNumber != null)
                            pw.Text('Account Number: ${invoice.accountNumber}',
                                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                          if (invoice.accountName != null)
                            pw.Text('Account Name: ${invoice.accountName}', style: const pw.TextStyle(fontSize: 9)),
                        ],
                        if (invoice.notes != null && invoice.notes!.isNotEmpty) ...[
                          pw.SizedBox(height: 10),
                          pw.Text('Notes: ${invoice.notes}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
                        ],
                      ],
                    ),
                  ),

                  // Financial Totals
                  pw.Expanded(
                    flex: 4,
                    child: pw.Column(
                      children: [
                        _buildTotalRow('Subtotal', AppConstants.formatNaira(invoice.subTotal)),
                        if (invoice.vatEnabled) ...[
                          pw.SizedBox(height: 4),
                          _buildTotalRow('VAT (7.5%)', AppConstants.formatNaira(invoice.vatAmount)),
                        ],
                        pw.SizedBox(height: 6),
                        pw.Divider(color: PdfColor.fromHex('CBD5E1')),
                        pw.SizedBox(height: 4),
                        _buildTotalRow(
                          'Total Due',
                          AppConstants.formatNaira(invoice.totalAmount),
                          isTotal: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              pw.Spacer(),

              // -------------------------------------------------------------
              // 5. WATERMARK / FOOTER (FREE STARTER ONLY)
              // -------------------------------------------------------------
              if (profile.isStarter) ...[
                pw.Center(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('F1F5F9'),
                      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(12)),
                    ),
                    child: pw.Text(
                      'Created with InvoiceNaija • Free Starter Tier • www.invoicenaijaapp.com',
                      style: pw.TextStyle(fontSize: 8, color: PdfColor.fromHex('64748B'), fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _buildTotalRow(String label, String value, {bool isTotal = false}) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            fontSize: isTotal ? 11 : 9,
            fontWeight: isTotal ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: isTotal ? PdfColor.fromHex('0F172A') : PdfColor.fromHex('64748B'),
          ),
        ),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: isTotal ? 12 : 9,
            fontWeight: isTotal ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: isTotal ? PdfColor.fromHex('16A34A') : PdfColor.fromHex('0F172A'),
          ),
        ),
      ],
    );
  }

  /// 1-Click WhatsApp Share with PDF File Attached
  static Future<void> shareInvoiceViaWhatsApp({
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final bytes = await generateInvoicePdf(invoice: invoice, profile: profile);
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/${invoice.invoiceNumber}.pdf');
    await file.writeAsBytes(bytes);

    final message = '''
Hello ${invoice.customerName},

Please find attached your invoice *${invoice.invoiceNumber}* for *${AppConstants.formatNaira(invoice.totalAmount)}*.

Due Date: ${invoice.dueDate != null ? AppConstants.formatDate(invoice.dueDate!) : 'Upon receipt'}

Thank you for your business!
— ${profile.businessName ?? 'InvoiceNaija'}
''';

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: message,
        subject: 'Invoice ${invoice.invoiceNumber}',
      ),
    );
  }

  /// Print or Preview PDF Document directly in Flutter
  static Future<void> printInvoice({
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final bytes = await generateInvoicePdf(invoice: invoice, profile: profile);
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => bytes,
      name: '${invoice.invoiceNumber}.pdf',
    );
  }
}
