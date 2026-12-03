import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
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
              content: Text('Receipt saved: ${path.split('/').last}'),
              backgroundColor: AppColors.primary,
              duration: const Duration(seconds: 8),
              action: SnackBarAction(
                label: 'OPEN',
                textColor: AppColors.white,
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
              backgroundColor: AppColors.danger,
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
              content: Text('Receipt image saved: ${path.split('/').last}'),
              backgroundColor: AppColors.primary,
              duration: const Duration(seconds: 8),
              action: SnackBarAction(
                label: 'OPEN',
                textColor: AppColors.white,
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
              backgroundColor: AppColors.danger,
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
            backgroundColor: AppColors.danger,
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
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final logoUrl = _receipt.businessLogoUrl ?? _profile?.logoUrl;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          _receipt.receiptNumber,
          style: GoogleFonts.figtree(
            fontWeight: FontWeight.w800,
            fontSize: 20,
            letterSpacing: -0.3,
            color: AppColors.ink,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: AppTheme.flatCard(),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Receipt status',
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.muted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: AppTheme.statusChip(
                            background: AppColors.primaryTint,
                            borderColor: AppColors.primaryTintBorder,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.check_circle_rounded, size: 14, color: AppColors.primary),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'OFFICIAL RECEIPT',
                                  style: GoogleFonts.figtree(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primaryDeep,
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
                          icon: const Icon(Icons.share_rounded, size: 18, color: AppColors.white),
                          label: Text(
                            _isSharing ? 'Sharing...' : 'WhatsApp',
                            style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.white,
                            elevation: 0,
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _printReceipt,
                          icon: const Icon(Icons.print_rounded, size: 18, color: AppColors.ink),
                          label: Text(
                            'Print',
                            style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.ink),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isDownloading ? null : _downloadReceiptPdf,
                          icon: _isDownloading
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: AppColors.ink, strokeWidth: 2))
                              : const Icon(Icons.picture_as_pdf_rounded, size: 18, color: AppColors.ink),
                          label: Text(
                            _isDownloading ? 'Saving...' : 'Save PDF',
                            style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.ink),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isDownloadingImage ? null : _downloadReceiptImage,
                          icon: _isDownloadingImage
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: AppColors.ink, strokeWidth: 2))
                              : const Icon(Icons.image_rounded, size: 18, color: AppColors.ink),
                          label: Text(
                            _isDownloadingImage ? 'Saving...' : 'Save Image',
                            style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.ink),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.primaryTint,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.primaryTintBorder, width: 1),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.primaryTintBorder),
                    ),
                    child: const Icon(Icons.verified_rounded, color: AppColors.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Payment received in full',
                          style: GoogleFonts.figtree(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDeep,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _receipt.formatAmount(_receipt.amount),
                            style: GoogleFonts.figtree(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            Container(
              decoration: AppTheme.flatCard(withShadow: true),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                              style: GoogleFonts.figtree(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                            if (_profile?.businessPhone != null)
                              Text(
                                _profile!.businessPhone!,
                                textAlign: TextAlign.right,
                                style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
                              ),
                            if (_profile?.businessEmail != null)
                              Text(
                                _profile!.businessEmail!,
                                textAlign: TextAlign.right,
                                style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const Divider(height: 32, color: AppColors.border),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Invoice reference', style: GoogleFonts.figtree(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500), maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(_receipt.invoiceNumber, style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Payment date', style: GoogleFonts.figtree(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500), maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(AppConstants.formatDate(_receipt.paymentDate), style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text('Payment method', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(_receipt.formattedPaymentMethod, textAlign: TextAlign.right, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),

                  const Divider(height: 24, color: AppColors.border),

                  Text(
                    'Received from',
                    style: GoogleFonts.figtree(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _receipt.customerName,
                    style: GoogleFonts.figtree(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  if (_receipt.customerPhone != null && _receipt.customerPhone!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(_receipt.customerPhone!, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted)),
                  ],
                  if (_receipt.customerAddress != null && _receipt.customerAddress!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(_receipt.customerAddress!, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted)),
                  ],

                  const Divider(height: 28, color: AppColors.border),

                  Text(
                    'Paid items',
                    style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted),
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
                                  style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink),
                                ),
                                Text(
                                  '${item.quantity} × ${_receipt.formatAmount(item.unitPrice)}',
                                  style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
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
                              style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                  const Divider(height: 28, color: AppColors.border),

                  _buildSummaryRow('Total invoiced', _receipt.formatAmount(_effectiveInvoice.totalAmount)),
                  const SizedBox(height: 8),
                  _buildSummaryRow('Amount received', _receipt.formatAmount(_receipt.amount), isTotal: true, color: AppColors.primaryDeep),
                  const SizedBox(height: 8),
                  _buildSummaryRow('Balance due', _receipt.formatAmount(0), color: AppColors.primaryDeep),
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
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.figtree(
              fontSize: isTotal ? 15 : 13,
              fontWeight: isTotal ? FontWeight.w700 : FontWeight.w500,
              color: isTotal ? AppColors.ink : AppColors.muted,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              value,
              style: GoogleFonts.figtree(
                fontSize: isTotal ? 17 : 14,
                fontWeight: isTotal ? FontWeight.w800 : FontWeight.w700,
                letterSpacing: isTotal ? -0.3 : 0,
                color: color ?? (isTotal ? AppColors.primaryDeep : AppColors.ink),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
