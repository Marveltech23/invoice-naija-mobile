import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../models/receipt.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/pdf_generator_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import 'create_invoice_screen.dart';
import 'customer_detail_screen.dart';
import 'receipt_detail_screen.dart';
import '../widgets/cached_business_logo.dart';
import '../widgets/network_error_dialog.dart';
import 'package:open_filex/open_filex.dart';

class InvoiceDetailScreen extends StatefulWidget {
  final Invoice invoice;
  final UserProfile? profile;

  const InvoiceDetailScreen({
    super.key,
    required this.invoice,
    this.profile,
  });

  @override
  State<InvoiceDetailScreen> createState() => _InvoiceDetailScreenState();
}

class _InvoiceDetailScreenState extends State<InvoiceDetailScreen> {
  late Invoice _invoice;
  UserProfile? _profile;
  WorkspaceSummary? _activeWorkspace;
  bool _isSharing = false;
  bool _isDownloading = false;
  bool _isDownloadingImage = false;
  bool _isConvertingToReceipt = false;

  bool get _canViewCosts =>
      _activeWorkspace == null || _activeWorkspace!.canViewCostsAndProfit;

  @override
  void initState() {
    super.initState();
    _invoice = widget.invoice;
    _profile = widget.profile;
    _loadContextAndPrivateCosts();
  }

  Future<void> _loadContextAndPrivateCosts() async {
    final results = await Future.wait<dynamic>([
      if (_profile == null) SupabaseService.getUserProfile() else Future.value(_profile),
      WorkspaceService.getActiveWorkspace().catchError((_) => null),
      SupabaseService.hydrateSingleInvoiceCosts(_invoice).catchError((_) => _invoice),
    ]);
    if (!mounted) return;
    setState(() {
      _profile = results[0] as UserProfile?;
      _activeWorkspace = results[1] as WorkspaceSummary?;
      _invoice = results[2] as Invoice;
    });
  }

  Future<void> _shareOnWhatsApp() async {
    setState(() => _isSharing = true);
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        await PdfGeneratorService.shareInvoiceViaWhatsApp(
          invoice: _invoice,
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
              context: 'share_invoice',
              fallbackMessage: 'Unable to share invoice right now. Please try again.',
            )),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _printOrDownload() async {
    try {
      final prof = _profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        await PdfGeneratorService.printInvoice(
          invoice: _invoice,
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
              context: 'print_invoice',
              fallbackMessage: 'Unable to print invoice right now. Please try again.',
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
        final path = await PdfGeneratorService.downloadInvoicePdf(
          invoice: _invoice,
          profile: prof,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ Invoice PDF saved: ${path.split('/').last}'),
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
        final path = await PdfGeneratorService.downloadInvoiceImage(
          invoice: _invoice,
          profile: prof,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ Invoice Image saved: ${path.split('/').last}'),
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

  Future<void> _handleConvertToReceipt() async {
    // Check if receipt already exists
    Receipt? existing = await SupabaseService.getReceiptForInvoice(_invoice.id);
    if (existing != null && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReceiptDetailScreen(receipt: existing, invoice: _invoice),
        ),
      );
      return;
    }

    // If not paid, confirm with user
    if (!_invoice.isPaid) {
      if (!mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.receipt_long, color: AppConstants.primary),
              const SizedBox(width: 8),
              Text('Convert to Receipt', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
            ],
          ),
          content: Text(
            'Mark this invoice as PAID IN FULL (${_invoice.formatAmount(_invoice.totalAmount)}) and generate an official stamped payment receipt for your customer?',
            style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate700),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Cancel', style: GoogleFonts.plusJakartaSans(color: AppConstants.slate500)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: Text('Issue Official Receipt', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white)),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }

    setState(() => _isConvertingToReceipt = true);
    try {
      final receipt = await SupabaseService.createReceiptForInvoice(_invoice);
      setState(() {
        _invoice = Invoice(
          id: _invoice.id,
          invoiceNumber: _invoice.invoiceNumber,
          customerName: _invoice.customerName,
          customerId: _invoice.customerId,
          customerPhone: _invoice.customerPhone,
          customerAddress: _invoice.customerAddress,
          items: _invoice.items,
          subTotal: _invoice.subTotal,
          vatEnabled: _invoice.vatEnabled,
          vatAmount: _invoice.vatAmount,
          totalAmount: _invoice.totalAmount,
          amountPaid: _invoice.totalAmount,
          balanceDue: 0.0,
          currency: _invoice.currency,
          status: 'paid',
          dueDate: _invoice.dueDate,
          createdAt: _invoice.createdAt,
          bankName: _invoice.bankName,
          accountNumber: _invoice.accountNumber,
          accountName: _invoice.accountName,
          businessNameSnapshot: _invoice.businessNameSnapshot,
          businessLogoUrl: _invoice.businessLogoUrl,
          notes: _invoice.notes,
          editCount: _invoice.editCount,
          userId: _invoice.userId,
          businessProfileId: _invoice.businessProfileId,
        );
      });

      if (mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ReceiptDetailScreen(
              receipt: receipt,
              invoice: _invoice,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _handleConvertToReceipt);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(NetworkErrorHelper.getFriendlyMessage(e)), backgroundColor: Colors.red),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isConvertingToReceipt = false);
    }
  }

  Future<void> _navigateToCustomer() async {
    // Look up customer in CRM by id or by name
    Customer? targetCustomer;
    final customers = await SupabaseService.getCustomers();
    if (_invoice.customerId != null) {
      targetCustomer = customers.where((c) => c.id == _invoice.customerId).firstOrNull;
    }
    targetCustomer ??= customers.where((c) => c.name.toLowerCase() == _invoice.customerName.toLowerCase()).firstOrNull;

    targetCustomer ??= Customer(
      id: _invoice.customerId ?? 'temp',
      name: _invoice.customerName,
      phone: _invoice.customerPhone,
      address: _invoice.customerAddress,
      createdAt: _invoice.createdAt,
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

  Future<void> _setStatus(String newStatus) async {
    await SupabaseService.updateInvoiceStatus(
      _invoice.id,
      newStatus,
      totalAmount: _invoice.totalAmount,
    );
    final userId = SupabaseService.currentUser?.id ?? '';
    if (userId.isNotEmpty) {
      InvoiceNotificationService.syncInvoiceNotifications(
        invoices: LocalCacheService.getCachedInvoices(),
        userId: userId,
      );
    }
    final isPaid = newStatus == 'paid';
    final isClosed = newStatus == 'cancelled' || newStatus == 'written_off';
    if (!mounted) return;
    setState(() {
      _invoice = Invoice(
        id: _invoice.id,
        invoiceNumber: _invoice.invoiceNumber,
        customerName: _invoice.customerName,
        customerId: _invoice.customerId,
        customerPhone: _invoice.customerPhone,
        customerAddress: _invoice.customerAddress,
        items: _invoice.items,
        subTotal: _invoice.subTotal,
        vatEnabled: _invoice.vatEnabled,
        vatAmount: _invoice.vatAmount,
        totalAmount: _invoice.totalAmount,
        amountPaid: isClosed ? _invoice.amountPaid : (isPaid ? _invoice.totalAmount : 0.0),
        balanceDue: (isPaid || isClosed) ? 0.0 : _invoice.totalAmount,
        currency: _invoice.currency,
        status: newStatus,
        dueDate: _invoice.dueDate,
        createdAt: _invoice.createdAt,
        bankName: _invoice.bankName,
        accountNumber: _invoice.accountNumber,
        accountName: _invoice.accountName,
        businessNameSnapshot: _invoice.businessNameSnapshot,
        businessLogoUrl: _invoice.businessLogoUrl,
        notes: _invoice.notes,
        editCount: _invoice.editCount,
        userId: _invoice.userId,
        businessProfileId: _invoice.businessProfileId,
      );
    });
  }

  Future<void> _toggleStatus() async {
    final newStatus = _invoice.isPaid || _invoice.isClosedUnpaid ? 'pending' : 'paid';
    await _setStatus(newStatus);
  }

  Future<void> _sendPaymentReminder() async {
    final bizName = _profile?.businessName ?? _invoice.businessNameSnapshot ?? 'our business';
    final amt = _invoice.formatAmount(
      _invoice.balanceDue > 0 ? _invoice.balanceDue : _invoice.totalAmount,
    );
    final dueText = _invoice.dueDate != null ? AppConstants.formatDate(_invoice.dueDate!) : 'recently';
    final bankBlock = (_invoice.bankName != null && _invoice.accountNumber != null)
        ? '\n\n*Payment Details:*\nBank: ${_invoice.bankName}\nAccount: ${_invoice.accountNumber}${_invoice.accountName != null ? '\nName: ${_invoice.accountName}' : ''}'
        : '';

    final msg = '''
Hello ${_invoice.customerName},

Friendly payment reminder for Invoice *${_invoice.invoiceNumber}* ($amt), due *$dueText*.

Please let us know once payment has been made so we can issue your official receipt.$bankBlock

Thank you!
— $bizName
''';

    await SharePlus.instance.share(
      ShareParams(
        text: msg.trim(),
        subject: 'Payment Reminder: ${_invoice.invoiceNumber}',
      ),
    );
  }

  Future<void> _openCloseUnpaidSheet() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Close Unpaid Invoice',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppConstants.slate900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Keep sequential numbering intact without deleting. Choose what happened:',
              style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () => Navigator.of(ctx).pop('cancelled'),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppConstants.slate50,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppConstants.slate200),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.block_rounded, color: AppConstants.slate700),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cancel Invoice (Not Delivered)',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 14, color: AppConstants.slate900),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Client did not proceed and no goods/work were delivered. Excludes from revenue, receivables & weekly checks.',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: () => Navigator.of(ctx).pop('written_off'),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFECDD3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Color(0xFFBE123C)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Write Off as Bad Debt (Client Ghosted)',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 14, color: const Color(0xFF9F1239)),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Work/goods were delivered but payment is uncollectible. Removes from pending checks, flags customer CRM, and can be reopened if paid later.',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
          ),
        ),
      ),
    );

    if (chosen == null || !mounted) return;
    try {
      await _setStatus(chosen);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              chosen == 'cancelled'
                  ? 'Invoice marked as Cancelled (Void).'
                  : 'Invoice written off as Bad Debt and cleared from pending checks.',
            ),
            backgroundColor: chosen == 'cancelled' ? AppConstants.slate800 : const Color(0xFFBE123C),
          ),
        );
      }
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'close_unpaid_invoice',
              fallbackMessage: 'Unable to update invoice status right now.',
            )),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPaid = _invoice.status.toLowerCase() == 'paid';
    final logo = _invoice.businessLogoUrl ?? _profile?.logoUrl;

    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppConstants.slate900),
          onPressed: () => Navigator.of(context).pop(true),
        ),
        title: Text(
          _invoice.invoiceNumber,
          style: GoogleFonts.plusJakartaSans(
            color: AppConstants.slate900,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined, color: AppConstants.primary),
            tooltip: 'Edit Invoice',
            onPressed: () async {
              final updated = await Navigator.of(context).push<Invoice>(
                MaterialPageRoute(
                  builder: (_) => CreateInvoiceScreen(invoiceToEdit: _invoice),
                ),
              );
              if (updated != null && mounted) {
                setState(() => _invoice = updated);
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
                  title: const Text('Delete Invoice'),
                  content: const Text('Are you sure you want to delete this invoice?'),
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
                await SupabaseService.deleteInvoice(_invoice.id);
                if (mounted) nav.pop(true);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Status & Actions Bar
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
                    Text(
                      'Payment Status',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppConstants.slate500,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: InkWell(
                        onTap: _toggleStatus,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: isPaid
                                ? Colors.green.shade50
                                : _invoice.isCancelled
                                    ? AppConstants.slate100
                                    : _invoice.isWrittenOff
                                        ? const Color(0xFFFFE4E6)
                                        : Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isPaid
                                  ? Colors.green.shade200
                                  : _invoice.isCancelled
                                      ? AppConstants.slate300
                                      : _invoice.isWrittenOff
                                          ? const Color(0xFFFECDD3)
                                          : Colors.amber.shade200,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isPaid
                                    ? Icons.check_circle
                                    : _invoice.isCancelled
                                        ? Icons.block
                                        : _invoice.isWrittenOff
                                            ? Icons.warning_amber_rounded
                                            : Icons.schedule,
                                size: 14,
                                color: isPaid
                                    ? Colors.green.shade700
                                    : _invoice.isCancelled
                                        ? AppConstants.slate700
                                        : _invoice.isWrittenOff
                                            ? const Color(0xFFBE123C)
                                            : Colors.amber.shade800,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  isPaid
                                      ? 'PAID (Tap to change)'
                                      : _invoice.isCancelled
                                          ? 'CANCELLED (Tap to Reopen)'
                                          : _invoice.isWrittenOff
                                              ? 'BAD DEBT (Tap to Reopen)'
                                              : 'PENDING (Tap to Mark Paid)',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: isPaid
                                        ? Colors.green.shade700
                                        : _invoice.isCancelled
                                            ? AppConstants.slate700
                                            : _invoice.isWrittenOff
                                                ? const Color(0xFFBE123C)
                                                : Colors.amber.shade800,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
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
                        onPressed: _isSharing ? null : _shareOnWhatsApp,
                        icon: const Icon(Icons.share, size: 16, color: Colors.white),
                        label: Text(
                          _isSharing ? 'Preparing...' : 'WhatsApp',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          elevation: 0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _printOrDownload,
                        icon: const Icon(Icons.print, size: 16, color: AppConstants.slate800),
                        label: Text(
                          'Print',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: AppConstants.slate800),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          side: const BorderSide(color: AppConstants.slate300),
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
                        onPressed: _isDownloading ? null : _downloadPdf,
                        icon: _isDownloading
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.picture_as_pdf_outlined, size: 16, color: Colors.white),
                        label: Text(
                          _isDownloading ? 'Saving PDF...' : 'Download PDF',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.slate900,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          elevation: 0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _isDownloadingImage ? null : _downloadImage,
                        icon: _isDownloadingImage
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.image_outlined, size: 16, color: Colors.white),
                        label: Text(
                          _isDownloadingImage ? 'Saving Image...' : 'Download Image',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.primary,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          elevation: 0,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (!_invoice.isClosedUnpaid)
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _isConvertingToReceipt ? null : _handleConvertToReceipt,
                      icon: _isConvertingToReceipt
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Icon(Icons.receipt_long_rounded, size: 18, color: Colors.white),
                      label: Text(
                        _isConvertingToReceipt
                            ? 'Generating Official Receipt...'
                            : (_invoice.isPaid ? 'View Official Stamped Receipt' : 'Convert Invoice to Official Receipt'),
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: Colors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        elevation: 0,
                      ),
                    ),
                  ),
                if (_invoice.isOpenUnpaid) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _sendPaymentReminder,
                          icon: const Icon(Icons.notifications_active_outlined, size: 15, color: AppConstants.primaryDark),
                          label: Text(
                            'Remind Client',
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: AppConstants.primaryDark,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            side: const BorderSide(color: Color(0xFF86EFAC)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _openCloseUnpaidSheet,
                          icon: const Icon(Icons.block_rounded, size: 15, color: Color(0xFFBE123C)),
                          label: Text(
                            'Cancel / Bad Debt',
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: const Color(0xFFBE123C),
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            side: const BorderSide(color: Color(0xFFFECDD3)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_invoice.isClosedUnpaid) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _toggleStatus,
                      icon: const Icon(Icons.refresh_rounded, size: 16, color: AppConstants.primaryDark),
                      label: Text(
                        'Reopen Invoice as Pending',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: AppConstants.primaryDark,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        side: const BorderSide(color: AppConstants.primary),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 2. Private Owner Profit & Cost Card (Confidential — Privileged Roles Only)
          if (_canViewCosts && _invoice.hasCostData) ...[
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
                          'OWNER FINANCIAL BREAKDOWN',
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
                          'PRIVATE',
                          style: GoogleFonts.plusJakartaSans(fontSize: 9, color: Colors.white70, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: _buildDarkStat('Billed Revenue', _invoice.formatAmount(_invoice.subTotal))),
                      const SizedBox(width: 6),
                      Expanded(child: _buildDarkStat('Internal Cost', _invoice.formatAmount(_invoice.totalCost), color: Colors.orangeAccent)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildDarkStat(
                          'Net Profit',
                          _invoice.formatAmount(_invoice.totalProfit),
                          color: _invoice.totalProfit >= 0 ? const Color(0xFF4ADE80) : Colors.redAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PRIVATE UNIT COSTS',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: Colors.white60,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ..._invoice.items.where((i) => (i.costPrice ?? 0) > 0).map(
                          (item) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${item.description} (×${item.quantity})',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11, color: Colors.white),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 150),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerRight,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '${_invoice.formatAmount(item.unitCost)}/unit',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.orangeAccent,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          '(${item.profitMarginPercent.toStringAsFixed(0)}%)',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: item.profit >= 0 ? const Color(0xFF4ADE80) : Colors.redAccent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '🔒 This cost/profit breakdown is strictly for your records and is NEVER printed on client receipts, invoices, or WhatsApp exports.',
                    style: GoogleFonts.plusJakartaSans(fontSize: 10, color: Colors.white54, fontStyle: FontStyle.italic),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 3. Invoice Document Card Preview with Logo & CRM Link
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
                // Business Logo & Branding Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (logo != null && logo.isNotEmpty)
                      CachedBusinessLogo(
                        url: logo,
                        width: 52,
                        height: 52,
                        borderRadius: BorderRadius.circular(8),
                        fallback: const Icon(Icons.business, size: 36, color: AppConstants.primary),
                      )
                    else
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppConstants.primaryLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.receipt_long, color: AppConstants.primary, size: 24),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _invoice.businessNameSnapshot ?? _profile?.businessName ?? AppConstants.appName,
                            textAlign: TextAlign.right,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: AppConstants.slate900),
                          ),
                          Text(
                            'Date: ${AppConstants.formatDate(_invoice.createdAt)}',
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

                // Customer Details with Direct CRM Action
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('INVOICED TO', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                          const SizedBox(height: 2),
                          Text(_invoice.customerName, style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.bold, color: AppConstants.slate900)),
                          if (_invoice.customerPhone != null && _invoice.customerPhone!.isNotEmpty)
                            Text(_invoice.customerPhone!, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500)),
                          if (_invoice.customerAddress != null && _invoice.customerAddress!.isNotEmpty)
                            Text(_invoice.customerAddress!, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                        ],
                      ),
                    ),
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

                Text('ITEMS', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                const SizedBox(height: 8),

                ..._invoice.items.map((item) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.description, style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.slate900)),
                                Text('${item.quantity} x ${_invoice.formatAmount(item.unitPrice)}',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              _invoice.formatAmount(item.total),
                              style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.slate900),
                            ),
                          ),
                        ],
                      ),
                    )),

                const SizedBox(height: 14),
                const Divider(color: AppConstants.slate200),
                const SizedBox(height: 10),

                // Financial Summary
                _buildSummaryRow('Subtotal', _invoice.formatAmount(_invoice.subTotal)),
                if (_invoice.vatEnabled) ...[
                  const SizedBox(height: 6),
                  _buildSummaryRow('VAT (7.5%)', _invoice.formatAmount(_invoice.vatAmount), color: AppConstants.primaryDark),
                ],
                const SizedBox(height: 8),
                _buildSummaryRow('Total Amount', _invoice.formatAmount(_invoice.totalAmount), isTotal: true),

                if (_invoice.bankName != null || _invoice.accountNumber != null) ...[
                  const SizedBox(height: 20),
                  const Divider(color: AppConstants.slate200),
                  const SizedBox(height: 12),
                  Text('PAYMENT INSTRUCTIONS', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                  const SizedBox(height: 6),
                  if (_invoice.bankName != null)
                    Text('Bank: ${_invoice.bankName}', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate800)),
                  if (_invoice.accountNumber != null)
                    Text('Account Number: ${_invoice.accountNumber}', style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.slate900)),
                  if (_invoice.accountName != null)
                    Text('Account Name: ${_invoice.accountName}', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate800)),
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
