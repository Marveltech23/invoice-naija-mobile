import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/customer.dart';
import '../models/quotation.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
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

  String? get _currentUserId => SupabaseService.currentUser?.id;
  String? get _quotationCreatorId => _quotation.createdBy ?? _quotation.userId;

  bool get _isRestrictedPendingWorkspace =>
      _activeWorkspace == null && (_profile?.isInvitedTeamMember == true);

  bool get _canViewCosts => _activeWorkspace != null
      ? _activeWorkspace!.canViewCostsAndProfit
      : !_isRestrictedPendingWorkspace;

  bool get _canEditQuotation => _activeWorkspace != null
      ? _activeWorkspace!.canEditQuotation(_quotationCreatorId, _currentUserId)
      : !_isRestrictedPendingWorkspace;

  bool get _canConvertToInvoice => _activeWorkspace != null
      ? (_activeWorkspace!.canManageInvoices || _activeWorkspace!.canManageAllInvoices)
      : !_isRestrictedPendingWorkspace;

  @override
  void initState() {
    super.initState();
    _quotation = widget.quotation;
    _profile = LocalCacheService.getCachedUserProfile(
      expectedUserId: SupabaseService.currentUser?.id ?? '',
    );
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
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
        title: Text('Convert to invoice', style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink)),
        content: Text(
          'Generate an official invoice from this quotation using your current billing allowance?',
          style: GoogleFonts.figtree(color: AppColors.muted),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              minimumSize: const Size(0, 44),
            ),
            child: Text('Convert', style: GoogleFonts.figtree(color: AppColors.white, fontWeight: FontWeight.w700)),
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
            content: Text('Converted to invoice ${invoice.invoiceNumber}.'),
            backgroundColor: AppColors.primary,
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
          final upgraded = await PlanUpgradeDialog.show(
            context,
            title: 'Invoice Limit Reached',
            message: friendly,
          );
          if (upgraded == true && mounted) {
            await _loadProfile();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Plan activated! Tap Convert again to issue your invoice.'),
                backgroundColor: AppColors.primary,
              ),
            );
          }
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(friendly),
              backgroundColor: AppColors.danger,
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
            backgroundColor: AppColors.danger,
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
            createdBy: _quotation.createdBy,
            createdByNameSnapshot: _quotation.createdByNameSnapshot,
            businessProfileId: _quotation.businessProfileId,
          );
        });
        final msg = newStatus == 'accepted'
            ? 'Quotation marked as accepted.'
            : newStatus == 'rejected'
                ? 'Quotation marked as declined.'
                : 'Quotation reopened.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppColors.ink),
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
            backgroundColor: AppColors.danger,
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
        final path = await PdfGeneratorService.downloadQuotationPdf(
          quotation: _quotation,
          profile: prof,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Quotation PDF saved: ${path.split('/').last}'),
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
        final path = await PdfGeneratorService.downloadQuotationImage(
          quotation: _quotation,
          profile: prof,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Quotation image saved: ${path.split('/').last}'),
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

  @override
  Widget build(BuildContext context) {
    final logo = _profile?.logoUrl;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          _quotation.quotationNumber,
          style: GoogleFonts.figtree(
            fontWeight: FontWeight.w800,
            fontSize: 20,
            letterSpacing: -0.3,
            color: AppColors.ink,
          ),
        ),
        actions: [
          if (_canEditQuotation) ...[
            IconButton(
              icon: const Icon(Icons.edit_rounded, color: AppColors.ink),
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
              icon: const Icon(Icons.delete_rounded, color: AppColors.danger),
              onPressed: () async {
                final nav = Navigator.of(context);
                final messenger = ScaffoldMessenger.of(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text('Delete quotation', style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink)),
                    content: Text('Are you sure you want to delete this quotation?', style: GoogleFonts.figtree(color: AppColors.muted)),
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
                    await SupabaseService.deleteQuotation(_quotation.id);
                    if (mounted) nav.pop(true);
                  } catch (e, st) {
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(NetworkErrorHelper.getFriendlyMessage(
                            e,
                            stackTrace: st,
                            context: 'delete_quotation',
                            fallbackMessage: 'Unable to delete quotation right now.',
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
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Status', style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                      const SizedBox(height: 4),
                      Text(
                        _quotation.isConverted
                            ? 'Converted to invoice'
                            : _quotation.isRejected
                                ? 'Declined by client'
                                : _quotation.isAccepted
                                    ? 'Accepted by client'
                                    : _quotation.isExpired
                                        ? 'Expired'
                                        : 'Open estimate',
                        style: GoogleFonts.figtree(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: _quotation.isConverted || _quotation.isAccepted
                              ? AppColors.primaryDeep
                              : _quotation.isRejected
                                  ? AppColors.dangerDark
                                  : _quotation.isExpired
                                      ? AppColors.muted
                                      : AppColors.warningDark,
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
                  decoration: AppTheme.statusChip(
                    background: _quotation.isConverted || _quotation.isAccepted
                        ? AppColors.primaryTint
                        : _quotation.isRejected
                            ? AppColors.dangerTint
                            : _quotation.isExpired
                                ? AppColors.surfaceMuted
                                : AppColors.warningTint,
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
                    style: GoogleFonts.figtree(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _quotation.isConverted || _quotation.isAccepted
                          ? AppColors.primaryDeep
                          : _quotation.isRejected
                              ? AppColors.dangerDark
                              : _quotation.isExpired
                                  ? AppColors.muted
                                  : AppColors.warningDark,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          if (_canViewCosts && _quotation.hasCostData) ...[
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
                          'Owner profit estimate',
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
                      Expanded(child: _buildDarkStat('Quoted subtotal', _quotation.formatAmount(_quotation.subTotal))),
                      const SizedBox(width: 8),
                      Expanded(child: _buildDarkStat('Est. cost', _quotation.formatAmount(_quotation.totalCost), color: AppColors.warningBorder)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildDarkStat(
                          'Projected profit',
                          _quotation.formatAmount(_quotation.totalProfit),
                          color: _quotation.totalProfit >= 0 ? AppColors.primaryLight : AppColors.dangerBorder,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Hidden from client. Only quoted prices appear on exports.',
                    style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.inkMutedText),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          if (!_quotation.isConverted && !_quotation.isRejected && _canConvertToInvoice)
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _isConverting ? null : _handleConvert,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: _isConverting
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2))
                    : const Icon(Icons.swap_horiz_rounded, color: AppColors.white),
                label: Text(
                  _isConverting ? 'Converting to invoice...' : 'Convert to invoice',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.white),
                ),
              ),
            ),

          if (!_quotation.isConverted && _canEditQuotation) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (!_quotation.isAccepted)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUpdatingStatus ? null : () => _updateQuotationStatus('accepted'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        side: const BorderSide(color: AppColors.primaryTintBorder),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                      icon: const Icon(Icons.check_circle_rounded, size: 16, color: AppColors.primaryDeep),
                      label: Text(
                        'Accept',
                        style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.primaryDeep),
                      ),
                    ),
                  ),
                if (!_quotation.isAccepted && !_quotation.isRejected) const SizedBox(width: 8),
                if (!_quotation.isRejected)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUpdatingStatus ? null : () => _updateQuotationStatus('rejected'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        side: const BorderSide(color: AppColors.dangerBorder),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                      icon: const Icon(Icons.cancel_rounded, size: 16, color: AppColors.dangerDark),
                      label: Text(
                        'Decline',
                        style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.dangerDark),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUpdatingStatus ? null : () => _updateQuotationStatus('sent'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                      icon: const Icon(Icons.lock_open_rounded, size: 16, color: AppColors.ink),
                      label: Text(
                        'Reopen quote',
                        style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink),
                      ),
                    ),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 8),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isDownloading ? null : _downloadPdf,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _isDownloading
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink))
                      : const Icon(Icons.picture_as_pdf_rounded, color: AppColors.ink, size: 18),
                  label: Text(
                    _isDownloading ? 'Saving...' : 'Save PDF',
                    style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isDownloadingImage ? null : _downloadImage,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _isDownloadingImage
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink))
                      : const Icon(Icons.image_rounded, color: AppColors.ink, size: 18),
                  label: Text(
                    _isDownloadingImage ? 'Saving...' : 'Save Image',
                    style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 13),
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
                  onPressed: _isSharing ? null : _handleShareWhatsApp,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _isSharing
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary))
                      : const Icon(Icons.share_rounded, color: AppColors.primaryDeep, size: 18),
                  label: Text(
                    _isSharing ? 'Sharing...' : 'Share PDF',
                    style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.primaryDeep, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _printQuotation,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.print_rounded, color: AppColors.ink, size: 18),
                  label: Text(
                    'Print',
                    style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 13),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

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
                        width: 48,
                        height: 48,
                        borderRadius: BorderRadius.circular(10),
                        fallback: const Icon(Icons.business_rounded, size: 32, color: AppColors.primary),
                      )
                    else
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.primaryTint,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.request_quote_rounded, color: AppColors.primary, size: 22),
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
                            style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink),
                          ),
                          Text(
                            'Created: ${AppConstants.formatDate(_quotation.createdAt)}',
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
                          Text('Client', style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                          const SizedBox(height: 4),
                          Text(_quotation.customerName, style: GoogleFonts.figtree(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
                          if (_quotation.customerPhone != null) ...[
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                const Icon(Icons.phone_rounded, size: 14, color: AppColors.muted),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _quotation.customerPhone!,
                                    style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted),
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
                                  child: Icon(Icons.location_on_rounded, size: 14, color: AppColors.muted),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _quotation.customerAddress!,
                                    style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted),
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

                Text('Quoted items', style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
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
                                Text(item.description, style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink)),
                                Text('${item.quantity} × ${_quotation.formatAmount(item.unitPrice)}',
                                    style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(_quotation.formatAmount(item.total),
                              style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink)),
                        ],
                      ),
                    )),

                const SizedBox(height: 14),
                const Divider(color: AppColors.border),
                const SizedBox(height: 10),

                _buildSummaryRow('Subtotal', _quotation.formatAmount(_quotation.subTotal)),
                if (_quotation.vatEnabled) ...[
                  const SizedBox(height: 6),
                  _buildSummaryRow('VAT (7.5%)', _quotation.formatAmount(_quotation.vatAmount), color: AppColors.primaryDeep),
                ],
                const SizedBox(height: 8),
                _buildSummaryRow('Estimated total', _quotation.formatAmount(_quotation.totalAmount), isTotal: true),

                if (_quotation.notes != null && _quotation.notes!.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 8),
                  Text('Notes', style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  const SizedBox(height: 4),
                  Text(_quotation.notes!, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSoft)),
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
