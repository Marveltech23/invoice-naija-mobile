import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/receipt.dart';
import '../models/user_profile.dart';
import '../services/pdf_generator_service.dart';
import '../services/supabase_service.dart';
import '../widgets/cached_business_logo.dart';
import '../widgets/network_error_dialog.dart';
import 'package:open_filex/open_filex.dart';

class ReceiptDetailScreen extends StatefulWidget {
  final Receipt receipt;
  final Invoice? invoice;

  const ReceiptDetailScreen({
    super.key,
    required this.receipt,
    this.invoice,
  });

  @override
  State<ReceiptDetailScreen> createState() => _ReceiptDetailScreenState();
}

class _ReceiptDetailScreenState extends State<ReceiptDetailScreen> {
  late Receipt _receipt;
  Invoice? _invoice;
  UserProfile? _profile;
  bool _isDownloading = false;
  bool _isDownloadingImage = false;
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    _receipt = widget.receipt;
    _invoice = widget.invoice;
    _loadProfileAndInvoice();
  }

  Future<void> _loadProfileAndInvoice() async {
    final prof = await SupabaseService.getUserProfile();
    Invoice? inv = _invoice;
    if (inv == null && _receipt.invoiceId.isNotEmpty) {
      final invoices = await SupabaseService.getInvoices();
      inv = invoices.where((i) => i.id == _receipt.invoiceId).firstOrNull;
    }
    if (mounted) {
      setState(() {
        _profile = prof;
        _invoice = inv;
      });
    }
  }

  Invoice get _effectiveInvoice {
    return _invoice ??
        Invoice(
          id: _receipt.invoiceId,
          invoiceNumber: _receipt.invoiceNumber,
          customerName: _receipt.customerName,
          customerId: _receipt.customerId,
          customerPhone: _receipt.customerPhone,
          customerAddress: _receipt.customerAddress,
          items: _receipt.items,
          subTotal: _receipt.amount,
          vatEnabled: false,
          vatAmount: 0.0,
          totalAmount: _receipt.amount,
          amountPaid: _receipt.amount,
          balanceDue: 0.0,
          currency: _receipt.currency,
          status: 'paid',
          createdAt: _receipt.createdAt,
          businessNameSnapshot: _receipt.businessNameSnapshot,
          businessLogoUrl: _receipt.businessLogoUrl,
        );
  }

  Future<void> _downloadReceiptPdf() async {
    setState(() => _isDownloading = true);
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        final path = await PdfGeneratorService.downloadReceiptPdf(
          receipt: _receipt,
          invoice: _effectiveInvoice,
          profile: prof,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ Receipt saved to phone: ${path.split('/').last}'),
              backgroundColor: AppConstants.primary,
              duration: const Duration(seconds: 8),
              action: SnackBarAction(
                label: 'OPEN',
                textColor: Colors.amberAccent,
                onPressed: () => OpenFilex.open(path),
              ),
            ),
          );
        }
      }
    } catch (e, st) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _downloadReceiptPdf);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(NetworkErrorHelper.getFriendlyMessage(
                e,
                stackTrace: st,
                context: 'download_receipt_pdf',
                fallbackMessage: 'Unable to download receipt right now. Please try again.',
              )),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  Future<void> _downloadReceiptImage() async {
    setState(() => _isDownloadingImage = true);
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        final path = await PdfGeneratorService.downloadReceiptImage(
          receipt: _receipt,
          invoice: _effectiveInvoice,
          profile: prof,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ Receipt Image saved: ${path.split('/').last}'),
              backgroundColor: AppConstants.primary,
              duration: const Duration(seconds: 8),
              action: SnackBarAction(
                label: 'OPEN',
                textColor: Colors.amberAccent,
                onPressed: () => OpenFilex.open(path),
              ),
            ),
          );
        }
      }
    } catch (e, st) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _downloadReceiptImage);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(NetworkErrorHelper.getFriendlyMessage(
                e,
                stackTrace: st,
                context: 'download_receipt_image',
                fallbackMessage: 'Unable to download receipt image right now. Please try again.',
              )),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isDownloadingImage = false);
    }
  }

  Future<void> _shareReceiptWhatsApp() async {
    setState(() => _isSharing = true);
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        await PdfGeneratorService.shareReceiptViaWhatsApp(
          receipt: _receipt,
          invoice: _effectiveInvoice,
          profile: prof,
        );
      }
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'share_receipt',
              fallbackMessage: 'Unable to share receipt right now. Please try again.',
            )),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _printReceipt() async {
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        await PdfGeneratorService.printReceipt(
          receipt: _receipt,
          invoice: _effectiveInvoice,
          profile: prof,
        );
      }
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'print_receipt',
              fallbackMessage: 'Unable to print receipt right now. Please try again.',
            )),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final logoUrl = _receipt.businessLogoUrl ?? _profile?.logoUrl;

    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          _receipt.receiptNumber,
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: AppConstants.slate900,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Status & Action Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppConstants.slate200),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Receipt Status',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppConstants.slate600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.green.shade200),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.check_circle, size: 14, color: AppConstants.primary),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'OFFICIAL RECEIPT',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppConstants.primary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isSharing ? null : _shareReceiptWhatsApp,
                          icon: const Icon(Icons.share, size: 16, color: Colors.white),
                          label: Text(
                            _isSharing ? 'Sharing...' : 'Share WhatsApp',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF25D366),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _printReceipt,
                          icon: const Icon(Icons.print_outlined, size: 16, color: AppConstants.slate700),
                          label: Text(
                            'Print',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 12, color: AppConstants.slate800),
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            side: const BorderSide(color: AppConstants.slate300),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isDownloading ? null : _downloadReceiptPdf,
                          icon: _isDownloading
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                              : const Icon(Icons.picture_as_pdf_outlined, size: 16, color: Colors.white),
                          label: Text(
                            _isDownloading ? 'Saving PDF...' : 'Download PDF',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppConstants.slate900,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isDownloadingImage ? null : _downloadReceiptImage,
                          icon: _isDownloadingImage
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                              : const Icon(Icons.image_outlined, size: 16, color: Colors.white),
                          label: Text(
                            _isDownloadingImage ? 'Saving Image...' : 'Download Image',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppConstants.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Stamped Official Payment Banner
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF86EFAC), width: 1.5),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.verified, color: Color(0xFF15803D), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PAYMENT CONFIRMED & RECEIVED IN FULL',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF166534),
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _receipt.formatAmount(_receipt.amount),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: const Color(0xFF166534),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Printable Paper Card Container
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppConstants.slate200),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Business Header with Logo
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (logoUrl != null && logoUrl.isNotEmpty)
                        CachedBusinessLogo(
                          url: logoUrl,
                          width: 52,
                          height: 52,
                          borderRadius: BorderRadius.circular(10),
                          fallback: const SizedBox(),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _profile?.businessName ?? _receipt.businessNameSnapshot ?? 'InvoiceNaija Business',
                              textAlign: TextAlign.right,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppConstants.slate900,
                              ),
                            ),
                            if (_profile?.businessPhone != null)
                              Text(
                                _profile!.businessPhone!,
                                textAlign: TextAlign.right,
                                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                              ),
                            if (_profile?.businessEmail != null)
                              Text(
                                _profile!.businessEmail!,
                                textAlign: TextAlign.right,
                                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const Divider(height: 32, color: AppConstants.slate200),

                  // Receipt Meta Row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('INVOICE REFERENCE', style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate400, fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(_receipt.invoiceNumber, style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.slate800), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('PAYMENT DATE', style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate400, fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(AppConstants.formatDate(_receipt.paymentDate), style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.slate800), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // Payment Method
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text('Payment Method', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate600), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(_receipt.formattedPaymentMethod, textAlign: TextAlign.right, style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w700, color: AppConstants.slate900), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),

                  const Divider(height: 24, color: AppConstants.slate200),

                  // Received From
                  Text(
                    'RECEIVED WITH THANKS FROM',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: AppConstants.slate400,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _receipt.customerName,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppConstants.slate900,
                    ),
                  ),
                  if (_receipt.customerPhone != null && _receipt.customerPhone!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(_receipt.customerPhone!, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate600)),
                  ],
                  if (_receipt.customerAddress != null && _receipt.customerAddress!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(_receipt.customerAddress!, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate600)),
                  ],

                  const Divider(height: 28, color: AppConstants.slate200),

                  // Paid Items Table
                  Text(
                    'PAID ITEMS',
                    style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate400, letterSpacing: 0.5),
                  ),
                  const SizedBox(height: 8),

                  ..._receipt.items.map((item) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.description,
                                  style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.slate800),
                                ),
                                Text(
                                  '${item.quantity} × ${_receipt.formatAmount(item.unitPrice)}',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              _receipt.formatAmount(item.total),
                              style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.slate900),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                  const Divider(height: 28, color: AppConstants.slate200),

                  // Summary Totals with Overflow Protection
                  _buildSummaryRow('Total Invoiced', _receipt.formatAmount(_effectiveInvoice.totalAmount)),
                  const SizedBox(height: 8),
                  _buildSummaryRow('Amount Received', _receipt.formatAmount(_receipt.amount), isTotal: true, color: AppConstants.primary),
                  const SizedBox(height: 8),
                  _buildSummaryRow('Balance Due', _receipt.formatAmount(0), color: Colors.green.shade700),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isTotal = false, Color? color}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: isTotal ? 14 : 12,
            fontWeight: isTotal ? FontWeight.bold : FontWeight.w500,
            color: isTotal ? AppConstants.slate900 : AppConstants.slate600,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              value,
              style: GoogleFonts.plusJakartaSans(
                fontSize: isTotal ? 16 : 13,
                fontWeight: isTotal ? FontWeight.w900 : FontWeight.bold,
                color: color ?? (isTotal ? AppConstants.primary : AppConstants.slate900),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
