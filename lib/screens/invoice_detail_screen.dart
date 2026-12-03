import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../core/theme.dart';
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

  String? get _currentUserId => SupabaseService.currentUser?.id;
  String? get _invoiceCreatorId => _invoice.createdBy ?? _invoice.userId;

  bool get _isRestrictedPendingWorkspace =>
      _activeWorkspace == null && (_profile?.isInvitedTeamMember == true);

  bool get _canViewCosts => _activeWorkspace != null
      ? _activeWorkspace!.canViewCostsAndProfit
      : !_isRestrictedPendingWorkspace;

  bool get _canEditInvoice => _activeWorkspace != null
      ? _activeWorkspace!.canEditInvoice(_invoiceCreatorId, _currentUserId)
      : !_isRestrictedPendingWorkspace;

  bool get _canRecordPayments => _activeWorkspace != null
      ? _activeWorkspace!.canRecordPayments
      : !_isRestrictedPendingWorkspace;

  @override
  void initState() {
    super.initState();
    _invoice = widget.invoice;
    _profile = widget.profile ??
        LocalCacheService.getCachedUserProfile(
          expectedUserId: SupabaseService.currentUser?.id ?? '',
        );
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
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
            backgroundColor: AppColors.danger,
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
            backgroundColor: AppColors.danger,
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
              content: Text('Invoice PDF saved: ${path.split('/').last}'),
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
    } catch (e) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _downloadPdf);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(NetworkErrorHelper.getFriendlyMessage(e)), backgroundColor: AppColors.danger),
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
              content: Text('Invoice image saved: ${path.split('/').last}'),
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
    } catch (e) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _downloadImage);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(NetworkErrorHelper.getFriendlyMessage(e)), backgroundColor: AppColors.danger),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isDownloadingImage = false);
    }
  }

  Future<void> _handleConvertToReceipt() async {
    Receipt? existing = await SupabaseService.getReceiptForInvoice(_invoice.id);
    if (existing != null && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReceiptDetailScreen(receipt: existing, invoice: _invoice),
        ),
      );
      return;
    }

    if (!_invoice.isPaid) {
      if (!mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.receipt_long_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Convert to receipt',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 17, color: AppColors.ink),
                ),
              ),
            ],
          ),
          content: Text(
            'Mark this invoice as paid in full (${_invoice.formatAmount(_invoice.totalAmount)}) and issue an official receipt?',
            style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.muted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Cancel', style: GoogleFonts.figtree(color: AppColors.muted, fontWeight: FontWeight.w700)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('Issue Receipt', style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.white)),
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
          createdBy: _invoice.createdBy,
          createdByNameSnapshot: _invoice.createdByNameSnapshot,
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
            SnackBar(content: Text(NetworkErrorHelper.getFriendlyMessage(e)), backgroundColor: AppColors.danger),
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
    try {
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
          createdBy: _invoice.createdBy,
          createdByNameSnapshot: _invoice.createdByNameSnapshot,
          businessProfileId: _invoice.businessProfileId,
        );
      });
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'update_invoice_status',
              fallbackMessage: 'Unable to update invoice status right now.',
            )),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _toggleStatus() async {
    if (!_canRecordPayments) return;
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
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
                  'Close unpaid invoice',
                  style: GoogleFonts.figtree(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Keep invoice numbering intact without deleting. Choose what happened:',
                  style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted),
                ),
                const SizedBox(height: 16),
                InkWell(
                  onTap: () => Navigator.of(ctx).pop('cancelled'),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: AppTheme.flatCard(color: AppColors.background),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.block_rounded, color: AppColors.ink),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Cancel invoice (not delivered)',
                                style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Client did not proceed and no goods or work were delivered. Excludes from revenue, receivables, and weekly checks.',
                                style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => Navigator.of(ctx).pop('written_off'),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.dangerTint,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.dangerBorder),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: AppColors.danger),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Write off as bad debt',
                                style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.dangerDark),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Work or goods were delivered but payment is uncollectible. Clears pending checks and can be reopened if paid later.',
                                style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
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
                  ? 'Invoice marked as cancelled.'
                  : 'Invoice written off as bad debt.',
            ),
            backgroundColor: chosen == 'cancelled' ? AppColors.ink : AppColors.danger,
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
            backgroundColor: AppColors.danger,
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
          onPressed: () => Navigator.of(context).pop(true),
        ),
        title: Text(
          _invoice.invoiceNumber,
          style: GoogleFonts.figtree(
            color: AppColors.ink,
            fontWeight: FontWeight.w800,
            fontSize: 20,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          if (_canEditInvoice) ...[
            IconButton(
              icon: const Icon(Icons.edit_rounded, color: AppColors.ink),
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
              icon: const Icon(Icons.delete_rounded, color: AppColors.danger),
              onPressed: () async {
                final nav = Navigator.of(context);
                final messenger = ScaffoldMessenger.of(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text('Delete invoice', style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink)),
                    content: Text('Are you sure you want to delete this invoice?', style: GoogleFonts.figtree(color: AppColors.muted)),
                    actions: [
                      TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: Text('Delete', style: GoogleFonts.figtree(color: AppColors.danger, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  try {
                    await SupabaseService.deleteInvoice(_invoice.id);
                    if (mounted) nav.pop(true);
                  } catch (e, st) {
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(NetworkErrorHelper.getFriendlyMessage(
                            e,
                            stackTrace: st,
                            context: 'delete_invoice',
                            fallbackMessage: 'Unable to delete invoice right now.',
                          )),
                          backgroundColor: AppColors.danger,
                        ),
                      );
                    }
                  }
                }
              },
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: AppTheme.flatCard(),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Payment status',
                      style: GoogleFonts.figtree(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: InkWell(
                        onTap: _canRecordPayments ? _toggleStatus : null,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: AppTheme.statusChip(
                            background: isPaid
                                ? AppColors.primaryTint
                                : _invoice.isCancelled
                                    ? AppColors.surfaceMuted
                                    : _invoice.isWrittenOff
                                        ? AppColors.dangerTint
                                        : AppColors.warningTint,
                            borderColor: isPaid
                                ? AppColors.primaryTintBorder
                                : _invoice.isCancelled
                                    ? AppColors.border
                                    : _invoice.isWrittenOff
                                        ? AppColors.dangerBorder
                                        : AppColors.warningBorder,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isPaid
                                    ? Icons.check_circle_rounded
                                    : _invoice.isCancelled
                                        ? Icons.block_rounded
                                        : _invoice.isWrittenOff
                                            ? Icons.warning_amber_rounded
                                            : Icons.schedule_rounded,
                                size: 14,
                                color: isPaid
                                    ? AppColors.primaryDeep
                                    : _invoice.isCancelled
                                        ? AppColors.muted
                                        : _invoice.isWrittenOff
                                            ? AppColors.dangerDark
                                            : AppColors.warningDark,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  isPaid
                                      ? (_canRecordPayments ? 'PAID (Tap to change)' : 'PAID')
                                      : _invoice.isCancelled
                                          ? (_canRecordPayments ? 'CANCELLED (Tap to reopen)' : 'CANCELLED')
                                          : _invoice.isWrittenOff
                                              ? (_canRecordPayments ? 'BAD DEBT (Tap to reopen)' : 'BAD DEBT')
                                              : (_canRecordPayments ? 'PENDING (Tap to mark paid)' : 'PENDING'),
                                  style: GoogleFonts.figtree(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isPaid
                                        ? AppColors.primaryDeep
                                        : _invoice.isCancelled
                                            ? AppColors.muted
                                            : _invoice.isWrittenOff
                                                ? AppColors.dangerDark
                                                : AppColors.warningDark,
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
                if (!_invoice.isClosedUnpaid && (_invoice.isPaid || _canRecordPayments)) ...[
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: _isConvertingToReceipt ? null : _handleConvertToReceipt,
                      icon: _isConvertingToReceipt
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2))
                          : const Icon(Icons.receipt_long_rounded, size: 18, color: AppColors.white),
                      label: Text(
                        _isConvertingToReceipt
                            ? 'Generating receipt...'
                            : (_invoice.isPaid ? 'View official receipt' : 'Convert to official receipt'),
                        style: GoogleFonts.figtree(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: AppColors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isSharing ? null : _shareOnWhatsApp,
                        icon: const Icon(Icons.share_rounded, size: 18, color: AppColors.ink),
                        label: Text(
                          _isSharing ? 'Preparing...' : 'WhatsApp',
                          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          side: const BorderSide(color: AppColors.border),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _printOrDownload,
                        icon: const Icon(Icons.print_rounded, size: 18, color: AppColors.ink),
                        label: Text(
                          'Print',
                          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          side: const BorderSide(color: AppColors.border),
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
                        onPressed: _isDownloading ? null : _downloadPdf,
                        icon: _isDownloading
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: AppColors.ink, strokeWidth: 2))
                            : const Icon(Icons.picture_as_pdf_rounded, size: 18, color: AppColors.ink),
                        label: Text(
                          _isDownloading ? 'Saving...' : 'Save PDF',
                          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          side: const BorderSide(color: AppColors.border),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isDownloadingImage ? null : _downloadImage,
                        icon: _isDownloadingImage
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: AppColors.ink, strokeWidth: 2))
                            : const Icon(Icons.image_rounded, size: 18, color: AppColors.ink),
                        label: Text(
                          _isDownloadingImage ? 'Saving...' : 'Save Image',
                          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          side: const BorderSide(color: AppColors.border),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_invoice.isOpenUnpaid) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _sendPaymentReminder,
                          icon: const Icon(Icons.notifications_active_rounded, size: 16, color: AppColors.primaryDeep),
                          label: Text(
                            'Remind client',
                            style: GoogleFonts.figtree(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppColors.primaryDeep,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            side: const BorderSide(color: AppColors.primaryTintBorder),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                      if (_canEditInvoice) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _openCloseUnpaidSheet,
                            icon: const Icon(Icons.block_rounded, size: 16, color: AppColors.dangerDark),
                            label: Text(
                              'Close unpaid',
                              style: GoogleFonts.figtree(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: AppColors.dangerDark,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 46),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              side: const BorderSide(color: AppColors.dangerBorder),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                if (_invoice.isClosedUnpaid && _canRecordPayments) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: _toggleStatus,
                      icon: const Icon(Icons.lock_open_rounded, size: 18, color: AppColors.white),
                      label: Text(
                        'Reopen invoice as pending',
                        style: GoogleFonts.figtree(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: AppColors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 12),

          if (_canViewCosts && _invoice.hasCostData) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.ink,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.inkBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.lock_rounded, size: 16, color: AppColors.primaryLight),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Owner financial breakdown',
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryLight,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: AppTheme.statusChip(background: AppColors.inkSoft),
                        child: Text(
                          'PRIVATE',
                          style: GoogleFonts.figtree(fontSize: 10, color: AppColors.inkMutedText, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: _buildDarkStat('Billed revenue', _invoice.formatAmount(_invoice.subTotal))),
                      const SizedBox(width: 8),
                      Expanded(child: _buildDarkStat('Internal cost', _invoice.formatAmount(_invoice.totalCost), color: AppColors.warningBorder)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildDarkStat(
                          'Net profit',
                          _invoice.formatAmount(_invoice.totalProfit),
                          color: _invoice.totalProfit >= 0 ? AppColors.primaryLight : AppColors.dangerBorder,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.inkSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Private unit costs',
                          style: GoogleFonts.figtree(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkMutedText,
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
                                    style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.white),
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
                                          style: GoogleFonts.figtree(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.warningBorder,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          '(${item.profitMarginPercent.toStringAsFixed(0)}%)',
                                          style: GoogleFonts.figtree(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: item.profit >= 0 ? AppColors.primaryLight : AppColors.dangerBorder,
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
                    'Strictly for your internal records. Never shown on client invoices, receipts, or exports.',
                    style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.inkMutedText),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          Container(
            padding: const EdgeInsets.all(20),
            decoration: AppTheme.flatCard(withShadow: true),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (logo != null && logo.isNotEmpty)
                      CachedBusinessLogo(
                        url: logo,
                        width: 52,
                        height: 52,
                        borderRadius: BorderRadius.circular(10),
                        fallback: const Icon(Icons.business_rounded, size: 32, color: AppColors.primary),
                      )
                    else
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.primaryTint,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.receipt_long_rounded, color: AppColors.primary, size: 22),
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
                            style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink),
                          ),
                          Text(
                            'Date: ${AppConstants.formatDate(_invoice.createdAt)}',
                            style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),
                const Divider(color: AppColors.border),
                const SizedBox(height: 12),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Invoiced to', style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                          const SizedBox(height: 2),
                          Text(_invoice.customerName, style: GoogleFonts.figtree(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
                          if (_invoice.customerPhone != null && _invoice.customerPhone!.isNotEmpty)
                            Text(_invoice.customerPhone!, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted)),
                          if (_invoice.customerAddress != null && _invoice.customerAddress!.isNotEmpty)
                            Text(_invoice.customerAddress!, style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                        ],
                      ),
                    ),
                    InkWell(
                      onTap: _navigateToCustomer,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: AppTheme.statusChip(
                          background: AppColors.primaryTint,
                          borderColor: AppColors.primaryTintBorder,
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.person_rounded, size: 14, color: AppColors.primaryDeep),
                            const SizedBox(width: 4),
                            Text(
                              'Client profile',
                              style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryDeep),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),
                const Divider(color: AppColors.border),
                const SizedBox(height: 14),

                Text('Items', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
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
                                Text(item.description, style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink)),
                                Text('${item.quantity} × ${_invoice.formatAmount(item.unitPrice)}',
                                    style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              _invoice.formatAmount(item.total),
                              style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                            ),
                          ),
                        ],
                      ),
                    )),

                const SizedBox(height: 14),
                const Divider(color: AppColors.border),
                const SizedBox(height: 10),

                _buildSummaryRow('Subtotal', _invoice.formatAmount(_invoice.subTotal)),
                if (_invoice.vatEnabled) ...[
                  const SizedBox(height: 6),
                  _buildSummaryRow('VAT (7.5%)', _invoice.formatAmount(_invoice.vatAmount), color: AppColors.primaryDeep),
                ],
                const SizedBox(height: 8),
                _buildSummaryRow('Total amount', _invoice.formatAmount(_invoice.totalAmount), isTotal: true),

                if (_invoice.bankName != null || _invoice.accountNumber != null) ...[
                  const SizedBox(height: 20),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 12),
                  Text('Payment details', style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  const SizedBox(height: 6),
                  if (_invoice.bankName != null)
                    Text('Bank: ${_invoice.bankName}', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSoft)),
                  if (_invoice.accountNumber != null)
                    Text('Account number: ${_invoice.accountNumber}', style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  if (_invoice.accountName != null)
                    Text('Account name: ${_invoice.accountName}', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSoft)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDarkStat(String label, String value, {Color? color}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.figtree(fontSize: 11, fontWeight: FontWeight.w500, color: AppColors.inkMutedText)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: GoogleFonts.figtree(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: color ?? AppColors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isTotal = false, Color? color}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.figtree(
            fontSize: isTotal ? 15 : 13,
            fontWeight: isTotal ? FontWeight.w700 : FontWeight.w500,
            color: isTotal ? AppColors.ink : AppColors.muted,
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
                fontSize: isTotal ? 18 : 14,
                fontWeight: isTotal ? FontWeight.w800 : FontWeight.w700,
                letterSpacing: isTotal ? -0.5 : 0,
                color: color ?? (isTotal ? AppColors.primaryDeep : AppColors.ink),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
