import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../models/customer.dart';
import '../models/quotation.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import 'create_quotation_screen.dart';
import 'customer_detail_screen.dart';
import 'invoice_detail_screen.dart';
import '../services/pdf_generator_service.dart';
import '../widgets/cached_business_logo.dart';
import '../widgets/plan_upgrade_dialog.dart';
import '../widgets/network_error_dialog.dart';
import 'package:open_filex/open_filex.dart';

class QuotationDetailScreen extends StatefulWidget {
  final Quotation quotation;

  const QuotationDetailScreen({super.key, required this.quotation});

  @override
  State<QuotationDetailScreen> createState() => _QuotationDetailScreenState();
}

class _QuotationDetailScreenState extends State<QuotationDetailScreen> {
  late Quotation _quotation;
  UserProfile? _profile;
  WorkspaceSummary? _activeWorkspace;
  bool _isConverting = false;
  bool _isDownloading = false;
  bool _isDownloadingImage = false;
  bool _isSharing = false;
  bool _isUpdatingStatus = false;

  bool get _canViewCosts =>
      _activeWorkspace == null || _activeWorkspace!.canViewCostsAndProfit;

  @override
  void initState() {
    super.initState();
    _quotation = widget.quotation;
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final results = await Future.wait<dynamic>([
      SupabaseService.getUserProfile(),
      WorkspaceService.getActiveWorkspace().catchError((_) => null),
    ]);
    if (mounted) {
      setState(() {
        _profile = results[0] as UserProfile?;
        _activeWorkspace = results[1] as WorkspaceSummary?;
      });
    }
  }

  Future<void> _navigateToCustomer() async {
    Customer? targetCustomer;
    final customers = await SupabaseService.getCustomers();
    if (_quotation.customerId != null) {
      targetCustomer = customers.where((c) => c.id == _quotation.customerId).firstOrNull;
    }
    targetCustomer ??= customers.where((c) => c.name.toLowerCase() == _quotation.customerName.toLowerCase()).firstOrNull;

    targetCustomer ??= Customer(
      id: _quotation.customerId ?? 'temp',
      name: _quotation.customerName,
      phone: _quotation.customerPhone,
      address: _quotation.customerAddress,
      createdAt: _quotation.createdAt,
    );

    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CustomerDetailScreen(customer: targetCustomer!),
        ),
      );
    }
  }

  Future<void> _handleConvert() async {
    if (_quotation.isConverted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This quotation has already been converted to an invoice.')),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Convert to Invoice'),
        content: const Text(
          'This will automatically generate a new official invoice from this quotation using your current billing allowance. Continue?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.primary),
            child: const Text('Convert', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _isConverting = true);
    try {
      final invoice = await SupabaseService.convertQuotationToInvoice(_quotation);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Successfully converted to invoice ${invoice.invoiceNumber}!'),
            backgroundColor: AppConstants.primary,
          ),
        );
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => InvoiceDetailScreen(invoice: invoice)),
        );
      }
    } catch (e, st) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _handleConvert);
          return;
        }
        final friendly = NetworkErrorHelper.getFriendlyMessage(
          e,
          stackTrace: st,
          context: 'convert_quotation_to_invoice',
          fallbackMessage: 'Unable to convert quotation right now. Please try again.',
        );
        if (friendly.contains('3 free starter') ||
            friendly.contains('out of invoice units') ||
            friendly.contains('Upgrade to Pro')) {
          PlanUpgradeDialog.show(
            context,
            title: 'Invoice Limit Reached',
            message: friendly,
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(friendly),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isConverting = false);
    }
  }

  Future<void> _handleShareWhatsApp() async {
    setState(() => _isSharing = true);
    try {
      final profile = _profile ?? await SupabaseService.getUserProfile();
      if (profile != null) {
        await PdfGeneratorService.shareQuotationViaWhatsApp(
          quotation: _quotation,
          profile: profile,
        );
        return;
      }
      final message = '''
*QUOTATION / PRICE ESTIMATE*
*Quotation No:* ${_quotation.quotationNumber}
*For:* ${_quotation.customerName}
*Date:* ${AppConstants.formatDate(_quotation.createdAt)}

*ITEMS:*
${_quotation.items.map((i) => "• ${i.description} (x${i.quantity}) - ${_quotation.formatAmount(i.total)}").join("\n")}

*Subtotal:* ${_quotation.formatAmount(_quotation.subTotal)}
${_quotation.vatEnabled ? "*VAT (7.5%):* ${_quotation.formatAmount(_quotation.vatAmount)}\n" : ""}*TOTAL ESTIMATED:* *${_quotation.formatAmount(_quotation.totalAmount)}*

${_quotation.notes != null ? "\nNotes: ${_quotation.notes}\n" : ""}
Thank you for your business!
— ${profile?.businessName ?? 'InvoiceNaija'}
''';

      await SharePlus.instance.share(
        ShareParams(
          text: message,
          subject: 'Quotation ${_quotation.quotationNumber}',
        ),
      );
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'share_quotation',
              fallbackMessage: 'Unable to share quotation right now. Please try again.',
            )),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _updateQuotationStatus(String newStatus) async {
    if (_isUpdatingStatus) return;
    setState(() => _isUpdatingStatus = true);
    try {
      await SupabaseService.updateQuotationStatus(_quotation.id, newStatus);
      if (mounted) {
        setState(() {
          _quotation = Quotation(
            id: _quotation.id,
            quotationNumber: _quotation.quotationNumber,
            customerName: _quotation.customerName,
            customerId: _quotation.customerId,
            customerPhone: _quotation.customerPhone,
            customerAddress: _quotation.customerAddress,
            items: _quotation.items,
            subTotal: _quotation.subTotal,
            vatEnabled: _quotation.vatEnabled,
            vatAmount: _quotation.vatAmount,
            totalAmount: _quotation.totalAmount,
            currency: _quotation.currency,
            validUntil: _quotation.validUntil,
            notes: _quotation.notes,
            status: newStatus,
            convertedInvoiceId: _quotation.convertedInvoiceId,
            createdAt: _quotation.createdAt,
            userId: _quotation.userId,
            businessProfileId: _quotation.businessProfileId,
          );
        });
        final msg = newStatus == 'accepted'
            ? '✅ Quotation marked as Accepted.'
            : newStatus == 'rejected'
                ? 'Quotation marked as Declined (excluded from revenue).'
                : 'Quotation reopened as Sent.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppConstants.slate800),
        );
      }
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'update_quotation_status',
              fallbackMessage: 'Unable to update quotation status right now.',
            )),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  Future<void> _printQuotation() async {
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        await PdfGeneratorService.printQuotation(
          quotation: _quotation,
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
              context: 'print_quotation',
              fallbackMessage: 'Unable to print quotation right now. Please try again.',
            )),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _downloadPdf() async {
    setState(() => _isDownloading = true);
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        final path = await PdfGeneratorService.downloadQuotationPdf(
          quotation: _quotation,
          profile: prof,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ Quotation PDF saved: ${path.split('/').last}'),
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
    } catch (e) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _downloadPdf);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(NetworkErrorHelper.getFriendlyMessage(e)), backgroundColor: Colors.red),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  Future<void> _downloadImage() async {
    setState(() => _isDownloadingImage = true);
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        final path = await PdfGeneratorService.downloadQuotationImage(
          quotation: _quotation,
          profile: prof,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ Quotation Image saved: ${path.split('/').last}'),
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
    } catch (e) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _downloadImage);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(NetworkErrorHelper.getFriendlyMessage(e)), backgroundColor: Colors.red),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isDownloadingImage = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final logo = _profile?.logoUrl;

    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          _quotation.quotationNumber,
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: AppConstants.slate900,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined, color: AppConstants.primary),
            tooltip: 'Edit Quotation',
            onPressed: () async {
              final updated = await Navigator.of(context).push<Quotation>(
                MaterialPageRoute(
                  builder: (_) => CreateQuotationScreen(quotationToEdit: _quotation),
                ),
              );
              if (updated != null && mounted) {
                setState(() => _quotation = updated);
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.red),
            onPressed: () async {
              final nav = Navigator.of(context);
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Delete Quotation'),
                  content: const Text('Are you sure you want to delete this quotation?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Delete', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                await SupabaseService.deleteQuotation(_quotation.id);
                if (mounted) nav.pop(true);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Status card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppConstants.slate200),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Status', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                      const SizedBox(height: 4),
                      Text(
                        _quotation.isConverted
                            ? 'Converted to Invoice'
                            : _quotation.isRejected
                                ? 'Declined by Client'
                                : _quotation.isAccepted
                                    ? 'Accepted by Client'
                                    : _quotation.isExpired
                                        ? 'Validity Expired'
                                        : 'Sent / Open',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: _quotation.isConverted || _quotation.isAccepted
                              ? AppConstants.primaryDark
                              : _quotation.isRejected
                                  ? const Color(0xFFBE123C)
                                  : _quotation.isExpired
                                      ? AppConstants.slate600
                                      : const Color(0xFFB45309),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _quotation.isConverted || _quotation.isAccepted
                        ? AppConstants.primaryLight
                        : _quotation.isRejected
                            ? const Color(0xFFFFE4E6)
                            : _quotation.isExpired
                                ? AppConstants.slate200
                                : const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _quotation.isConverted
                        ? 'CONVERTED'
                        : _quotation.isRejected
                            ? 'DECLINED'
                            : _quotation.isAccepted
                                ? 'ACCEPTED'
                                : _quotation.isExpired
                                    ? 'EXPIRED'
                                    : 'ESTIMATE',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: _quotation.isConverted || _quotation.isAccepted
                          ? AppConstants.primaryDark
                          : _quotation.isRejected
                              ? const Color(0xFFBE123C)
                              : _quotation.isExpired
                                  ? AppConstants.slate700
                                  : const Color(0xFFB45309),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Private Owner Cost / Profit Breakdown (Privileged Roles Only)
          if (_canViewCosts && _quotation.hasCostData) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 10, offset: const Offset(0, 3)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.lock, size: 15, color: Color(0xFF4ADE80)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'OWNER PROFIT ESTIMATE',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF4ADE80),
                            letterSpacing: 0.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'CONFIDENTIAL',
                          style: GoogleFonts.plusJakartaSans(fontSize: 9, color: Colors.white70, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: _buildDarkStat('Quoted Subtotal', _quotation.formatAmount(_quotation.subTotal))),
                      const SizedBox(width: 6),
                      Expanded(child: _buildDarkStat('Est. Cost', _quotation.formatAmount(_quotation.totalCost), color: Colors.orangeAccent)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildDarkStat(
                          'Projected Profit',
                          _quotation.formatAmount(_quotation.totalProfit),
                          color: _quotation.totalProfit >= 0 ? const Color(0xFF4ADE80) : Colors.redAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '🔒 Hidden from client. Only quoted unit prices are shown on exports.',
                    style: GoogleFonts.plusJakartaSans(fontSize: 10, color: Colors.white54, fontStyle: FontStyle.italic),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Actions
          if (!_quotation.isConverted && !_quotation.isRejected)
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _isConverting ? null : _handleConvert,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: _isConverting
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.transform, color: Colors.white),
                label: Text(
                  _isConverting ? 'Converting to Invoice...' : 'Convert to Official Invoice',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ),

          if (!_quotation.isConverted) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (!_quotation.isAccepted)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUpdatingStatus ? null : () => _updateQuotationStatus('accepted'),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF86EFAC)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.check_circle_outline, size: 16, color: AppConstants.primaryDark),
                      label: Text(
                        'Mark Accepted',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: AppConstants.primaryDark),
                      ),
                    ),
                  ),
                if (!_quotation.isAccepted && !_quotation.isRejected) const SizedBox(width: 10),
                if (!_quotation.isRejected)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUpdatingStatus ? null : () => _updateQuotationStatus('rejected'),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFFECDD3)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.cancel_outlined, size: 16, color: Color(0xFFBE123C)),
                      label: Text(
                        'Mark Declined',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: const Color(0xFFBE123C)),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUpdatingStatus ? null : () => _updateQuotationStatus('sent'),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppConstants.slate300),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 16, color: AppConstants.slate700),
                      label: Text(
                        'Reopen Quote',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: AppConstants.slate800),
                      ),
                    ),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _isDownloading ? null : _downloadPdf,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppConstants.slate900),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: _isDownloading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppConstants.slate900))
                        : const Icon(Icons.picture_as_pdf_outlined, color: AppConstants.slate900, size: 18),
                    label: Text(
                      _isDownloading ? 'Saving PDF...' : 'Download PDF',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: AppConstants.slate900, fontSize: 13),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _isDownloadingImage ? null : _downloadImage,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: _isDownloadingImage
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.image_outlined, color: Colors.white, size: 18),
                    label: Text(
                      _isDownloadingImage ? 'Saving Image...' : 'Download Image',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 13),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _isSharing ? null : _handleShareWhatsApp,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFF25D366)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: _isSharing
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF25D366)))
                        : const Icon(Icons.share, color: Color(0xFF25D366), size: 18),
                    label: Text(
                      _isSharing ? 'Sharing...' : 'Share PDF',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: const Color(0xFF25D366), fontSize: 13),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _printQuotation,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppConstants.slate300),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.print_outlined, color: AppConstants.slate700, size: 18),
                    label: Text(
                      'Print',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: AppConstants.slate800, fontSize: 13),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Quotation Details Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppConstants.slate200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Business Branding Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (logo != null && logo.isNotEmpty)
                      CachedBusinessLogo(
                        url: logo,
                        width: 48,
                        height: 48,
                        borderRadius: BorderRadius.circular(8),
                        fallback: const Icon(Icons.business, size: 32, color: AppConstants.primary),
                      )
                    else
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppConstants.primaryLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.request_quote, color: AppConstants.primary, size: 22),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _profile?.businessName ?? AppConstants.appName,
                            textAlign: TextAlign.right,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: AppConstants.slate900),
                          ),
                          Text(
                            'Created: ${AppConstants.formatDate(_quotation.createdAt)}',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),
                const Divider(color: AppConstants.slate200),
                const SizedBox(height: 12),

                // Customer info with direct CRM link
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('CUSTOMER DETAILS', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                          const SizedBox(height: 4),
                          Text(_quotation.customerName, style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.bold, color: AppConstants.slate900)),
                          if (_quotation.customerPhone != null) ...[
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                const Icon(Icons.phone, size: 13, color: AppConstants.slate500),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _quotation.customerPhone!,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate600),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_quotation.customerAddress != null) ...[
                            const SizedBox(height: 2),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 2),
                                  child: Icon(Icons.location_on, size: 13, color: AppConstants.slate500),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _quotation.customerAddress!,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate600),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: _navigateToCustomer,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppConstants.primaryLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.person, size: 14, color: AppConstants.primary),
                            const SizedBox(width: 4),
                            Text(
                              'CRM Profile',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.primary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),
                const Divider(color: AppConstants.slate200),
                const SizedBox(height: 14),

                Text('QUOTED ITEMS', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                const SizedBox(height: 10),

                ..._quotation.items.map((item) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.description, style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w600, color: AppConstants.slate900)),
                                Text('${item.quantity} x ${_quotation.formatAmount(item.unitPrice)}',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500)),
                              ],
                            ),
                          ),
                          Text(_quotation.formatAmount(item.total),
                              style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.bold, color: AppConstants.slate900)),
                        ],
                      ),
                    )),

                const SizedBox(height: 14),
                const Divider(color: AppConstants.slate200),
                const SizedBox(height: 10),

                _buildSummaryRow('Subtotal', _quotation.formatAmount(_quotation.subTotal)),
                if (_quotation.vatEnabled) ...[
                  const SizedBox(height: 6),
                  _buildSummaryRow('VAT (7.5%)', _quotation.formatAmount(_quotation.vatAmount), color: AppConstants.primaryDark),
                ],
                const SizedBox(height: 8),
                _buildSummaryRow('Estimated Total', _quotation.formatAmount(_quotation.totalAmount), isTotal: true),

                if (_quotation.notes != null && _quotation.notes!.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Divider(color: AppConstants.slate200),
                  const SizedBox(height: 8),
                  Text('NOTES / TERMS', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                  const SizedBox(height: 4),
                  Text(_quotation.notes!, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate700)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDarkStat(String label, String value, {Color? color}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 10, color: Colors.white60)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: color ?? Colors.white,
              ),
            ),
          ),
        ],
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
            color: isTotal ? AppConstants.slate900 : AppConstants.slate500,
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
                fontSize: isTotal ? 16 : 12,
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
