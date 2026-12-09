import 'dart:io';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/quotation.dart';
import '../models/receipt.dart';
import '../models/user_profile.dart';
import '../widgets/cached_business_logo.dart';

class PdfGeneratorService {
  static Future<pw.ImageProvider?> _loadCachedLogoImage(String? logoUrl) async {
    if (logoUrl == null || logoUrl.trim().isEmpty) return null;
    try {
      final cachedFile = await CachedBusinessLogo.resolveCachedFile(logoUrl);
      if (cachedFile != null && await cachedFile.exists()) {
        final bytes = await cachedFile.readAsBytes();
        if (bytes.isNotEmpty) {
          return pw.MemoryImage(bytes);
        }
      }
      return await networkImage(logoUrl);
    } catch (_) {
      return null;
    }
  }
  /// Generates the raw PDF bytes for an invoice (or quotation via labels)
  static Future<Uint8List> generateInvoicePdf({
    required Invoice invoice,
    required UserProfile profile,
    String documentBadge = 'INVOICE',
    String recipientHeading = 'BILL TO',
    String dueDateLabel = 'Due',
    String totalLabel = 'Total Due',
    String? accentHex,
  }) async {
    final pdf = pw.Document();
    final currencyCode = invoice.currency.toUpperCase();
    final rawAccent = accentHex ??
        (invoice.brandColorSnapshot != null && invoice.brandColorSnapshot!.trim().isNotEmpty
            ? UserProfile.normalizeBrandColor(invoice.brandColorSnapshot).substring(1).toUpperCase()
            : profile.brandColorHex);
    final effectiveBadge = (documentBadge == 'INVOICE' && invoice.isCancelled)
        ? 'CANCELLED INVOICE'
        : (documentBadge == 'INVOICE' && invoice.isWrittenOff)
            ? 'WRITTEN OFF (BAD DEBT)'
            : documentBadge;
    final effectiveAccent = (documentBadge == 'INVOICE' && invoice.isCancelled)
        ? '64748B'
        : (documentBadge == 'INVOICE' && invoice.isWrittenOff)
            ? 'DC2626'
            : rawAccent;

    final logoUrl = UserProfile.resolveLogoUrl(invoice.businessLogoUrl) ?? invoice.businessLogoUrl ?? profile.logoUrl;
    final pw.ImageProvider? logoImage = await _loadCachedLogoImage(logoUrl);

    final shouldShowSignature = invoice.enableSignatureSnapshot ?? profile.enableSignature;
    final rawSigUrl = shouldShowSignature
        ? (UserProfile.resolveLogoUrl(invoice.businessSignatureUrl) ?? invoice.businessSignatureUrl ?? profile.signatureUrl)
        : null;
    final pw.ImageProvider? signatureImage = await _loadCachedLogoImage(rawSigUrl);

    final effectiveShowBank = invoice.showBankAccount ?? true;
    final effectivePaymentInstructions = (invoice.paymentInstructionsSnapshot != null &&
            invoice.paymentInstructionsSnapshot!.trim().isNotEmpty)
        ? invoice.paymentInstructionsSnapshot!.trim()
        : (profile.showPaymentInstructions &&
                profile.paymentInstructions != null &&
                profile.paymentInstructions!.trim().isNotEmpty)
            ? profile.paymentInstructions!.trim()
            : null;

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
                          if (profile.taxId != null && profile.taxId!.trim().isNotEmpty) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'Tax ID / RC: ${profile.taxId!.trim()}',
                              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                            ),
                          ],
                          if (profile.businessAddress != null) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              profile.businessAddress!,
                              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                            ),
                          ],
                          if (profile.taxId != null && profile.taxId!.trim().isNotEmpty) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'Tax ID / RC: ${profile.taxId!.trim()}',
                              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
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
                          color: PdfColor.fromHex(effectiveAccent),
                          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                        ),
                        child: pw.Text(
                          effectiveBadge,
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
                          '$dueDateLabel: ${AppConstants.formatDate(invoice.dueDate!)}',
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
              // 2. CLIENT SECTION
              // -------------------------------------------------------------
              pw.Text(
                recipientHeading,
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
                        child: pw.Text('UNIT PRICE ($currencyCode)',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('475569'))),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(8),
                        child: pw.Text('TOTAL ($currencyCode)',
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
                          child: pw.Text(AppConstants.formatDocCurrency(item.unitPrice, currency: invoice.currency),
                              textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          child: pw.Text(AppConstants.formatDocCurrency(item.total, currency: invoice.currency),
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
                        if (effectiveShowBank &&
                            (invoice.bankName != null || invoice.accountNumber != null)) ...[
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
                        if (effectivePaymentInstructions != null) ...[
                          pw.SizedBox(height: 8),
                          pw.Text(
                            'Payment Terms: $effectivePaymentInstructions',
                            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Financial Totals
                  pw.Expanded(
                    flex: 4,
                    child: pw.Column(
                      children: [
                        _buildTotalRow('Subtotal', AppConstants.formatDocCurrency(invoice.subTotal, currency: invoice.currency)),
                        if (invoice.vatEnabled) ...[
                          pw.SizedBox(height: 4),
                          _buildTotalRow('VAT (7.5%)', AppConstants.formatDocCurrency(invoice.vatAmount, currency: invoice.currency)),
                        ],
                        pw.SizedBox(height: 6),
                        pw.Divider(color: PdfColor.fromHex('CBD5E1')),
                        pw.SizedBox(height: 4),
                        _buildTotalRow(
                          totalLabel,
                          AppConstants.formatDocCurrency(invoice.totalAmount, currency: invoice.currency),
                          isTotal: true,
                          accentHex: effectiveAccent,
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              if (signatureImage != null) ...[
                pw.SizedBox(height: 16),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Image(signatureImage, height: 38, fit: pw.BoxFit.contain),
                      pw.SizedBox(height: 4),
                      pw.Container(width: 130, height: 0.8, color: PdfColor.fromHex('CBD5E1')),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        'Authorized Signature',
                        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                ),
              ],

              pw.Spacer(),

              // -------------------------------------------------------------
              // 5. REFERRAL FOOTER (FREE STARTER ONLY — REMOVED ON ALL PAID PLANS)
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
                      'Powered by InvoiceNaija - www.invoicenaijaapp.com',
                      style: pw.TextStyle(fontSize: 8, color: PdfColor.fromHex('475569'), fontWeight: pw.FontWeight.bold),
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

  static pw.Widget _buildTotalRow(
    String label,
    String value, {
    bool isTotal = false,
    String accentHex = '16A34A',
  }) {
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
            color: isTotal ? PdfColor.fromHex(accentHex) : PdfColor.fromHex('0F172A'),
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

Please find attached your invoice *${invoice.invoiceNumber}* for *${invoice.formatAmount(invoice.totalAmount)}*.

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

  /// Direct download of invoice PDF to phone storage (Downloads directory)
  static Future<String> downloadInvoicePdf({
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final bytes = await generateInvoicePdf(invoice: invoice, profile: profile);
    final filename = '${invoice.invoiceNumber}.pdf';
    return await saveFileToPhone(bytes: bytes, filename: filename);
  }

  /// Generates high-resolution PNG image bytes for an invoice
  static Future<Uint8List> generateInvoiceImageBytes({
    required Invoice invoice,
    required UserProfile profile,
    double dpi = 200,
  }) async {
    final pdfBytes = await generateInvoicePdf(invoice: invoice, profile: profile);
    await for (final page in Printing.raster(pdfBytes, pages: [0], dpi: dpi)) {
      return await page.toPng();
    }
    throw Exception('Failed to rasterize invoice into image');
  }

  /// Direct download of invoice image (.png) to phone storage (Downloads directory)
  static Future<String> downloadInvoiceImage({
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final bytes = await generateInvoiceImageBytes(invoice: invoice, profile: profile);
    final filename = '${invoice.invoiceNumber}.png';
    return await saveFileToPhone(bytes: bytes, filename: filename);
  }

  /// Generates the raw PDF bytes for a quotation / estimate
  static Future<Uint8List> generateQuotationPdf({
    required Quotation quotation,
    required UserProfile profile,
  }) async {
    final mockInvoice = Invoice(
      id: quotation.id,
      invoiceNumber: quotation.quotationNumber,
      customerName: quotation.customerName,
      customerId: quotation.customerId,
      customerPhone: quotation.customerPhone,
      customerAddress: quotation.customerAddress,
      items: quotation.items,
      subTotal: quotation.subTotal,
      vatEnabled: quotation.vatEnabled,
      vatAmount: quotation.vatAmount,
      totalAmount: quotation.totalAmount,
      currency: quotation.currency,
      status: quotation.status,
      dueDate: quotation.validUntil,
      createdAt: quotation.createdAt,
      bankName: profile.enableBankDetails ? profile.bankName : null,
      accountNumber: profile.enableBankDetails ? profile.accountNumber : null,
      accountName: profile.enableBankDetails ? profile.accountName : null,
      businessNameSnapshot: profile.businessName,
      businessLogoUrl: profile.logoUrl,
      businessSignatureUrl: profile.enableSignature ? profile.signatureUrl : null,
      brandColorSnapshot: profile.brandColor,
      paymentInstructionsSnapshot:
          profile.showPaymentInstructions ? profile.paymentInstructions : null,
      showBankAccount: profile.enableBankDetails,
      enableSignatureSnapshot: profile.enableSignature,
      notes: quotation.notes,
    );
    return generateInvoicePdf(
      invoice: mockInvoice,
      profile: profile,
      documentBadge: 'PRICE QUOTATION',
      recipientHeading: 'QUOTATION PREPARED FOR',
      dueDateLabel: 'Valid Until',
      totalLabel: 'Estimated Total',
      accentHex: profile.brandColorHex,
    );
  }

  /// 1-Click WhatsApp Share with Quotation PDF Attached
  static Future<void> shareQuotationViaWhatsApp({
    required Quotation quotation,
    required UserProfile profile,
  }) async {
    final bytes = await generateQuotationPdf(quotation: quotation, profile: profile);
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/${quotation.quotationNumber}.pdf');
    await file.writeAsBytes(bytes);

    final validUntilStr = quotation.validUntil != null
        ? 'Valid Until: ${AppConstants.formatDate(quotation.validUntil!)}\n'
        : '';

    final message = '''
Hello ${quotation.customerName},

Please find attached your price quotation *${quotation.quotationNumber}* for *${quotation.formatAmount(quotation.totalAmount)}*.

Date: ${AppConstants.formatDate(quotation.createdAt)}
${validUntilStr}Thank you for considering our services!
— ${profile.businessName ?? 'InvoiceNaija'}
''';

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: message,
        subject: 'Quotation ${quotation.quotationNumber}',
      ),
    );
  }

  /// Direct download of quotation PDF to phone storage (Downloads directory)
  static Future<String> downloadQuotationPdf({
    required Quotation quotation,
    required UserProfile profile,
  }) async {
    final bytes = await generateQuotationPdf(quotation: quotation, profile: profile);
    final filename = '${quotation.quotationNumber}.pdf';
    return await saveFileToPhone(bytes: bytes, filename: filename);
  }

  /// Generates high-resolution PNG image bytes for a quotation
  static Future<Uint8List> generateQuotationImageBytes({
    required Quotation quotation,
    required UserProfile profile,
    double dpi = 200,
  }) async {
    final pdfBytes = await generateQuotationPdf(quotation: quotation, profile: profile);
    await for (final page in Printing.raster(pdfBytes, pages: [0], dpi: dpi)) {
      return await page.toPng();
    }
    throw Exception('Failed to rasterize quotation into image');
  }

  /// Direct download of quotation image (.png) to phone storage (Downloads directory)
  static Future<String> downloadQuotationImage({
    required Quotation quotation,
    required UserProfile profile,
  }) async {
    final bytes = await generateQuotationImageBytes(quotation: quotation, profile: profile);
    final filename = '${quotation.quotationNumber}.png';
    return await saveFileToPhone(bytes: bytes, filename: filename);
  }

  /// Print or Preview Quotation PDF directly in Flutter
  static Future<void> printQuotation({
    required Quotation quotation,
    required UserProfile profile,
  }) async {
    final bytes = await generateQuotationPdf(quotation: quotation, profile: profile);
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => bytes,
      name: '${quotation.quotationNumber}.pdf',
    );
  }

  /// Generates the raw PDF bytes for an official payment receipt
  static Future<Uint8List> generateReceiptPdf({
    required Receipt receipt,
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final pdf = pw.Document();

    final logoUrl = UserProfile.resolveLogoUrl(
          receipt.businessLogoUrl ?? invoice.businessLogoUrl,
        ) ??
        receipt.businessLogoUrl ??
        invoice.businessLogoUrl ??
        profile.logoUrl;
    final pw.ImageProvider? logoImage = await _loadCachedLogoImage(logoUrl);

    final shouldShowSignature = invoice.enableSignatureSnapshot ?? profile.enableSignature;
    final rawSigUrl = shouldShowSignature
        ? (UserProfile.resolveLogoUrl(invoice.businessSignatureUrl) ??
            invoice.businessSignatureUrl ??
            profile.signatureUrl)
        : null;
    final pw.ImageProvider? signatureImage = await _loadCachedLogoImage(rawSigUrl);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header: Brand & Meta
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
                            profile.businessName ?? receipt.businessNameSnapshot ?? 'Business Name',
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
                          if (profile.taxId != null && profile.taxId!.trim().isNotEmpty) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'Tax ID / RC: ${profile.taxId!.trim()}',
                              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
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
                          color: PdfColor.fromHex('DCFCE7'),
                          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                        ),
                        child: pw.Text(
                          'OFFICIAL RECEIPT',
                          style: pw.TextStyle(
                            fontSize: 12,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('15803D'),
                          ),
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Text(
                        receipt.receiptNumber,
                        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('0F172A')),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Invoice Ref: ${receipt.invoiceNumber}',
                        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Date: ${AppConstants.formatDate(receipt.paymentDate)}',
                        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Method: ${receipt.formattedPaymentMethod}',
                        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                ],
              ),

              pw.SizedBox(height: 20),

              // Payment Confirmed Stamp Badge
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('F0FDF4'),
                  border: pw.Border.all(color: PdfColor.fromHex('86EFAC'), width: 1.5),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'PAYMENT CONFIRMED & RECEIVED',
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('166534'),
                      ),
                    ),
                    pw.Text(
                      AppConstants.formatDocCurrency(receipt.amount, currency: receipt.currency),
                      style: pw.TextStyle(
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('166534'),
                      ),
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 20),

              // Customer Info
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('F8FAFC'),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'RECEIVED WITH THANKS FROM:',
                      style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('64748B')),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      receipt.customerName,
                      style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('0F172A')),
                    ),
                    if (receipt.customerPhone != null && receipt.customerPhone!.isNotEmpty) ...[
                      pw.SizedBox(height: 2),
                      pw.Text('Phone: ${receipt.customerPhone!}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    ],
                    if (receipt.customerAddress != null && receipt.customerAddress!.isNotEmpty) ...[
                      pw.SizedBox(height: 2),
                      pw.Text('Address: ${receipt.customerAddress!}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    ],
                  ],
                ),
              ),

              pw.SizedBox(height: 20),

              // Items Table
              pw.Table(
                border: pw.TableBorder(
                  bottom: pw.BorderSide(color: PdfColor.fromHex('E2E8F0'), width: 1),
                  horizontalInside: pw.BorderSide(color: PdfColor.fromHex('F1F5F9'), width: 1),
                ),
                columnWidths: {
                  0: const pw.FlexColumnWidth(5),
                  1: const pw.FlexColumnWidth(1.5),
                  2: const pw.FlexColumnWidth(2.5),
                  3: const pw.FlexColumnWidth(2.5),
                },
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: PdfColor.fromHex('F1F5F9')),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text('DESCRIPTION', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text('QTY', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text('PRICE', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text('TOTAL', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                      ),
                    ],
                  ),
                  ...receipt.items.map((item) {
                    return pw.TableRow(
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text(item.description, style: const pw.TextStyle(fontSize: 9)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text('${item.quantity}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text(AppConstants.formatDocCurrency(item.unitPrice, currency: receipt.currency), textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 9)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text(AppConstants.formatDocCurrency(item.total, currency: receipt.currency), textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 9)),
                        ),
                      ],
                    );
                  }),
                ],
              ),

              pw.SizedBox(height: 16),

              // Summary
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  pw.Container(
                    width: 220,
                    child: pw.Column(
                      children: [
                        _buildTotalRow('Total Invoiced', AppConstants.formatDocCurrency(invoice.totalAmount, currency: receipt.currency)),
                        pw.SizedBox(height: 4),
                        _buildTotalRow(
                          'Amount Paid',
                          AppConstants.formatDocCurrency(receipt.amount, currency: receipt.currency),
                          isTotal: true,
                          accentHex: profile.brandColorHex,
                        ),
                        pw.SizedBox(height: 4),
                        _buildTotalRow(
                          'Balance Remaining',
                          AppConstants.formatDocCurrency(
                            (invoice.totalAmount - receipt.amount).clamp(0.0, double.infinity),
                            currency: receipt.currency,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              if (signatureImage != null) ...[
                pw.SizedBox(height: 16),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Image(signatureImage, height: 38, fit: pw.BoxFit.contain),
                      pw.SizedBox(height: 4),
                      pw.Container(width: 130, height: 0.8, color: PdfColor.fromHex('CBD5E1')),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        'Authorized Signature',
                        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                ),
              ],

              pw.Spacer(),

              // Footer (Free Starter carries referral footer; paid plans stay white-label)
              pw.Divider(color: PdfColor.fromHex('CBD5E1')),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Thank you for your prompt payment!', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                  pw.Text(
                    profile.isStarter
                        ? 'Powered by InvoiceNaija - www.invoicenaijaapp.com'
                        : 'Official Electronic Receipt',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey500),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  /// Direct download of receipt PDF to phone storage (Downloads directory)
  static Future<String> downloadReceiptPdf({
    required Receipt receipt,
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final bytes = await generateReceiptPdf(receipt: receipt, invoice: invoice, profile: profile);
    final filename = '${receipt.receiptNumber}.pdf';
    return await saveFileToPhone(bytes: bytes, filename: filename);
  }

  /// Generates high-resolution PNG image bytes for a receipt
  static Future<Uint8List> generateReceiptImageBytes({
    required Receipt receipt,
    required Invoice invoice,
    required UserProfile profile,
    double dpi = 200,
  }) async {
    final pdfBytes = await generateReceiptPdf(receipt: receipt, invoice: invoice, profile: profile);
    await for (final page in Printing.raster(pdfBytes, pages: [0], dpi: dpi)) {
      return await page.toPng();
    }
    throw Exception('Failed to rasterize receipt into image');
  }

  /// Direct download of receipt image (.png) to phone storage (Downloads directory)
  static Future<String> downloadReceiptImage({
    required Receipt receipt,
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final bytes = await generateReceiptImageBytes(receipt: receipt, invoice: invoice, profile: profile);
    final filename = '${receipt.receiptNumber}.png';
    return await saveFileToPhone(bytes: bytes, filename: filename);
  }

  /// Print or Preview Receipt PDF directly in Flutter
  static Future<void> printReceipt({
    required Receipt receipt,
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final bytes = await generateReceiptPdf(receipt: receipt, invoice: invoice, profile: profile);
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => bytes,
      name: '${receipt.receiptNumber}.pdf',
    );
  }

  /// Share Receipt via WhatsApp
  static Future<void> shareReceiptViaWhatsApp({
    required Receipt receipt,
    required Invoice invoice,
    required UserProfile profile,
  }) async {
    final bytes = await generateReceiptPdf(receipt: receipt, invoice: invoice, profile: profile);
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/${receipt.receiptNumber}.pdf');
    await file.writeAsBytes(bytes);

    final message = '''
Hello ${receipt.customerName},

Thank you for your payment! Please find attached your official payment receipt *${receipt.receiptNumber}* for *${receipt.formatAmount(receipt.amount)}*.

Invoice Ref: ${receipt.invoiceNumber}
Date: ${AppConstants.formatDate(receipt.paymentDate)}
Status: PAID IN FULL

Thank you for your business!
— ${profile.businessName ?? receipt.businessNameSnapshot ?? 'InvoiceNaija'}
''';

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: message,
        subject: 'Payment Receipt ${receipt.receiptNumber}',
      ),
    );
  }

  /// Generic phone storage saver (saves directly to Downloads folder on Android)
  static Future<String> saveFileToPhone({
    required Uint8List bytes,
    required String filename,
  }) async {
    try {
      Directory? targetDir;
      if (Platform.isAndroid) {
        final publicDownload = Directory('/storage/emulated/0/Download');
        if (await publicDownload.exists()) {
          targetDir = publicDownload;
        } else {
          targetDir = await getExternalStorageDirectory();
        }
      }
      targetDir ??= await getApplicationDocumentsDirectory();

      final file = File('${targetDir.path}/$filename');
      await file.writeAsBytes(bytes);
      return file.path;
    } catch (_) {
      final appDir = await getApplicationDocumentsDirectory();
      final file = File('${appDir.path}/$filename');
      await file.writeAsBytes(bytes);
      return file.path;
    }
  }

  /// Backward-compatible alias for saveFileToPhone
  static Future<String> savePdfToPhone({
    required Uint8List bytes,
    required String filename,
  }) => saveFileToPhone(bytes: bytes, filename: filename);

  /// Opens a file previously saved with [saveFileToPhone].
  ///
  /// Files in the public Download folder would require READ_EXTERNAL_STORAGE
  /// (Android 11-12) or READ_MEDIA_IMAGES (Android 13+, PNG) to open, so a
  /// private copy in the app cache is opened instead. Opening an app-private
  /// file needs no storage permission.
  static Future<OpenResult> openSavedFile(String savedPath) async {
    final source = File(savedPath);
    try {
      final cacheDir = await getTemporaryDirectory();
      if (!source.absolute.path.startsWith(cacheDir.absolute.path)) {
        final openDir = Directory('${cacheDir.path}/opened_files');
        await openDir.create(recursive: true);
        final name = savedPath.split(Platform.pathSeparator).last;
        final copy = await source.copy('${openDir.path}/$name');
        return await OpenFilex.open(copy.path);
      }
    } catch (_) {
      // Fall through and try the original path.
    }
    return await OpenFilex.open(savedPath);
  }
}
