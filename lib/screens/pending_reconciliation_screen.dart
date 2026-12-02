import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../services/reconciliation_service.dart';
import '../services/supabase_service.dart';
import '../widgets/network_error_dialog.dart';
import 'invoice_detail_screen.dart';

enum _InvoiceDecision { paid, stillPending, cancelled, writtenOff }

class PendingReconciliationScreen extends StatefulWidget {
  final List<Invoice> invoicesToReview;
  final bool isForced;
  final bool isWeeklyAudit;
  final String headline;
  final String reason;
  final UserProfile? profile;

  const PendingReconciliationScreen({
    super.key,
    required this.invoicesToReview,
    required this.isForced,
    required this.isWeeklyAudit,
    required this.headline,
    required this.reason,
    this.profile,
  });

  @override
  State<PendingReconciliationScreen> createState() =>
      _PendingReconciliationScreenState();
}

class _PendingReconciliationScreenState
    extends State<PendingReconciliationScreen> {
  final Map<String, _InvoiceDecision> _decisions = {};
  final Set<String> _extendDueDateIds = {};
  bool _isSaving = false;
  late List<Invoice> _dueInvoices;
  late List<Invoice> _upcomingInvoices;

  @override
  void initState() {
    super.initState();
    _partitionInvoices();
  }

  void _partitionInvoices() {
    final now = DateTime.now();
    _dueInvoices = widget.invoicesToReview
        .where((inv) => WeeklyReconciliationService.isDueOrOverdue(inv, now: now))
        .toList();
    _upcomingInvoices = widget.invoicesToReview
        .where((inv) => !WeeklyReconciliationService.isDueOrOverdue(inv, now: now))
        .toList();
  }

  int get _totalCount => widget.invoicesToReview.length;
  int get _confirmedCount => _decisions.length;
  int get _remainingCount => _totalCount - _confirmedCount;
  bool get _allConfirmed => _remainingCount == 0;

  int get _paidCount =>
      _decisions.values.where((d) => d == _InvoiceDecision.paid).length;
  int get _pendingCount =>
      _decisions.values.where((d) => d == _InvoiceDecision.stillPending).length;

  double get _paidTotalAmount {
    double sum = 0;
    for (final inv in widget.invoicesToReview) {
      if (_decisions[inv.id] == _InvoiceDecision.paid) {
        sum += inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount;
      }
    }
    return sum;
  }

  Future<void> _sendWhatsAppReminder(Invoice invoice) async {
    final bizName = widget.profile?.businessName ??
        invoice.businessNameSnapshot ??
        'our business';
    final amountText = invoice.formatAmount(
      invoice.balanceDue > 0 ? invoice.balanceDue : invoice.totalAmount,
    );
    final dueText = invoice.dueDate != null
        ? AppConstants.formatDate(invoice.dueDate!)
        : 'recently';

    final bankSection = (invoice.bankName != null &&
            invoice.accountNumber != null)
        ? '\n\n*Payment Details:*\nBank: ${invoice.bankName}\nAccount: ${invoice.accountNumber}${invoice.accountName != null ? '\nName: ${invoice.accountName}' : ''}'
        : '';

    final message = '''
Hello ${invoice.customerName},

Friendly payment reminder for Invoice *${invoice.invoiceNumber}* ($amountText), which was due on *$dueText*.

Please let us know once payment has been made so we can update our records and send your official receipt.$bankSection

Thank you!
— $bizName
''';

    await SharePlus.instance.share(
      ShareParams(
        text: message.trim(),
        subject: 'Payment Reminder: ${invoice.invoiceNumber}',
      ),
    );
  }

  Future<void> _confirmRemainingUpcomingAsPending() async {
    final undecided = _upcomingInvoices
        .where((inv) => !_decisions.containsKey(inv.id))
        .toList();
    if (undecided.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Confirm Upcoming Pending Invoices',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: Text(
          'Have you verified that the remaining ${undecided.length} not-yet-due invoice${undecided.length == 1 ? '' : 's'} have NOT been paid yet?\n\nNote: Due/overdue invoices must always be confirmed individually.',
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
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text(
              'Confirm Still Pending',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      setState(() {
        for (final inv in undecided) {
          _decisions[inv.id] = _InvoiceDecision.stillPending;
        }
      });
    }
  }

  Future<void> _submitReconciliation() async {
    if (!_allConfirmed || _isSaving) return;

    setState(() => _isSaving = true);

    try {
      final paidIds = <String>[];
      final closedIds = <String>[];
      final pendingIds = <String>[];

      for (final inv in widget.invoicesToReview) {
        final decision = _decisions[inv.id];
        if (decision == _InvoiceDecision.paid) {
          await SupabaseService.updateInvoiceStatus(
            inv.id,
            'paid',
            totalAmount: inv.totalAmount,
          );
          paidIds.add(inv.id);
        } else if (decision == _InvoiceDecision.cancelled) {
          await SupabaseService.updateInvoiceStatus(
            inv.id,
            'cancelled',
            totalAmount: inv.totalAmount,
          );
          closedIds.add(inv.id);
        } else if (decision == _InvoiceDecision.writtenOff) {
          await SupabaseService.updateInvoiceStatus(
            inv.id,
            'written_off',
            totalAmount: inv.totalAmount,
          );
          closedIds.add(inv.id);
        } else {
          if (_extendDueDateIds.contains(inv.id)) {
            final baseDate = (inv.dueDate != null && inv.dueDate!.isAfter(DateTime.now()))
                ? inv.dueDate!
                : DateTime.now();
            await SupabaseService.extendInvoiceDueDate(
              inv.id,
              baseDate.add(const Duration(days: 7)),
            );
          }
          pendingIds.add(inv.id);
        }
      }

      final userId = SupabaseService.currentUser?.id ?? '';
      if (userId.isNotEmpty) {
        // Check whether all unpaid invoices were covered (weekly audit or manual full check)
        final cached = LocalCacheService.getCachedInvoices();
        final allUnpaidCovered = cached
            .where((i) => i.isOpenUnpaid)
            .every((i) => paidIds.contains(i.id) || closedIds.contains(i.id) || pendingIds.contains(i.id));

        await WeeklyReconciliationService.recordAuditCompletion(
          userId: userId,
          confirmedPendingIds: pendingIds,
          markedPaidIds: [...paidIds, ...closedIds],
          markWeeklyCycleComplete: widget.isWeeklyAudit || allUnpaidCovered,
        );

        await InvoiceNotificationService.syncInvoiceNotifications(
          invoices: cached,
          userId: userId,
        );
      }

      if (mounted) {
        final summaryParts = <String>[];
        if (paidIds.isNotEmpty) {
          summaryParts.add('${paidIds.length} marked Paid');
        }
        if (closedIds.isNotEmpty) {
          summaryParts.add('${closedIds.length} closed');
        }
        if (pendingIds.isNotEmpty) {
          summaryParts.add('${pendingIds.length} confirmed Pending');
        }
        final summaryText = summaryParts.join(', ');

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '✅ Records updated ($summaryText). Next weekly check in 7 days.',
            ),
            backgroundColor: AppConstants.primary,
            duration: const Duration(seconds: 5),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e, st) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(
            context,
            onRetry: _submitReconciliation,
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(NetworkErrorHelper.getFriendlyMessage(
                e,
                stackTrace: st,
                context: 'weekly_reconciliation_submit',
                fallbackMessage: 'Unable to update your records right now. Please try again.',
              )),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _totalCount > 0 ? (_confirmedCount / _totalCount) : 1.0;

    return PopScope(
      canPop: !widget.isForced,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.isForced && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Please confirm each pending invoice (Paid or Still Pending) to keep your weekly records accurate.',
              ),
              backgroundColor: Color(0xFF0F172A),
              duration: Duration(seconds: 3),
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: AppConstants.slate50,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: !widget.isForced,
          leading: widget.isForced
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: Icon(
                    Icons.verified_user_rounded,
                    color: AppConstants.primary,
                  ),
                )
              : IconButton(
                  icon: const Icon(Icons.arrow_back, color: AppConstants.slate900),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.headline,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: AppConstants.slate900,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                widget.isForced
                    ? 'Mandatory Weekly Bookkeeping Verification'
                    : 'Pending Invoice Status Check',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: widget.isForced
                      ? const Color(0xFFDC2626)
                      : AppConstants.slate500,
                ),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            // Sticky Header Banner + Progress Tracker
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  bottom: BorderSide(color: AppConstants.slate200),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: widget.isForced
                          ? const Color(0xFFFEF2F2)
                          : const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: widget.isForced
                            ? const Color(0xFFFECACA)
                            : const Color(0xFFBBF7D0),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          widget.isForced
                              ? Icons.notifications_active_rounded
                              : Icons.fact_check_rounded,
                          color: widget.isForced
                              ? const Color(0xFFDC2626)
                              : AppConstants.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.reason,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                              color: widget.isForced
                                  ? const Color(0xFF991B1B)
                                  : const Color(0xFF166534),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Confirmed $_confirmedCount of $_totalCount',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.slate800,
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _buildMiniPill(
                            '$_paidCount Paid',
                            const Color(0xFFDCFCE7),
                            const Color(0xFF15803D),
                          ),
                          _buildMiniPill(
                            '$_pendingCount Pending',
                            const Color(0xFFFEF3C7),
                            const Color(0xFFB45309),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 7,
                      backgroundColor: AppConstants.slate200,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        _allConfirmed
                            ? AppConstants.primary
                            : const Color(0xFFF59E0B),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Scrollable Checklist of Invoices
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  if (_dueInvoices.isNotEmpty) ...[
                    _buildSectionHeader(
                      'DUE DATE REACHED / OVERDUE (${_dueInvoices.length})',
                      const Color(0xFFDC2626),
                      Icons.warning_amber_rounded,
                    ),
                    const SizedBox(height: 10),
                    ..._dueInvoices.map((inv) => _buildInvoiceCheckCard(inv, isUrgent: true)),
                    const SizedBox(height: 16),
                  ],
                  if (_upcomingInvoices.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(
                          child: _buildSectionHeader(
                            'OTHER OPEN PENDING INVOICES (${_upcomingInvoices.length})',
                            const Color(0xFFB45309),
                            Icons.schedule_rounded,
                          ),
                        ),
                        if (_upcomingInvoices.any((i) => !_decisions.containsKey(i.id)))
                          TextButton(
                            onPressed: _confirmRemainingUpcomingAsPending,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Rest Still Pending',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFFB45309),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ..._upcomingInvoices.map((inv) => _buildInvoiceCheckCard(inv, isUrgent: false)),
                  ],
                ],
              ),
            ),

            // Sticky Bottom Submit Bar
            Container(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                MediaQuery.of(context).padding.bottom + 14,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppConstants.slate200)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_paidCount > 0) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Payments Confirmed:',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppConstants.slate600,
                          ),
                        ),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$_paidCount Paid (${AppConstants.formatCurrency(_paidTotalAmount)})',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppConstants.primary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: (_allConfirmed && !_isSaving)
                          ? _submitReconciliation
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppConstants.primary,
                        disabledBackgroundColor: AppConstants.slate200,
                        foregroundColor: Colors.white,
                        disabledForegroundColor: AppConstants.slate500,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      icon: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              _allConfirmed
                                  ? Icons.check_circle_rounded
                                  : Icons.lock_clock_rounded,
                              size: 20,
                            ),
                      label: Text(
                        _isSaving
                            ? 'Updating Business Records...'
                            : _allConfirmed
                                ? 'Save & Complete Record Check'
                                : 'Confirm $_remainingCount Remaining to Continue',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniPill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color color, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInvoiceCheckCard(Invoice invoice, {required bool isUrgent}) {
    final decision = _decisions[invoice.id];
    final isMarkedPaid = decision == _InvoiceDecision.paid;
    final isMarkedPending = decision == _InvoiceDecision.stillPending;
    final isMarkedCancelled = decision == _InvoiceDecision.cancelled;
    final isMarkedWrittenOff = decision == _InvoiceDecision.writtenOff;
    final isExtended = _extendDueDateIds.contains(invoice.id);
    final badgeText = WeeklyReconciliationService.dueBadgeLabel(invoice);
    final displayAmount =
        invoice.balanceDue > 0 ? invoice.balanceDue : invoice.totalAmount;

    Color borderColor = AppConstants.slate200;
    if (isMarkedPaid) {
      borderColor = AppConstants.primary;
    } else if (isMarkedPending) {
      borderColor = const Color(0xFFF59E0B);
    } else if (isMarkedCancelled) {
      borderColor = AppConstants.slate600;
    } else if (isMarkedWrittenOff) {
      borderColor = const Color(0xFFBE123C);
    } else if (isUrgent) {
      borderColor = const Color(0xFFFCA5A5);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: borderColor,
          width: decision != null ? 1.8 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Invoice Number + Urgency Badge + View Button
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isUrgent
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    badgeText,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: isUrgent
                          ? const Color(0xFFDC2626)
                          : const Color(0xFFB45309),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  invoice.invoiceNumber,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.slate600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => InvoiceDetailScreen(
                        invoice: invoice,
                        profile: widget.profile,
                      ),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.visibility_outlined,
                          size: 14, color: AppConstants.slate500),
                      const SizedBox(width: 3),
                      Text(
                        'View',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.slate500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Customer & Amount Row (Overflow-proof for billions/trillions)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      invoice.customerName,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.slate900,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      invoice.dueDate != null
                          ? 'Due: ${AppConstants.formatDate(invoice.dueDate!)}'
                          : 'Created: ${AppConstants.formatDate(invoice.createdAt)}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppConstants.slate500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      invoice.formatAmount(displayAmount),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: isMarkedPaid
                            ? AppConstants.primary
                            : AppConstants.slate900,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Decision Question
          Text(
            'Has this customer paid?',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppConstants.slate500,
            ),
          ),
          const SizedBox(height: 8),

          // 1-Tap Paid vs Still Pending Toggle Row
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _decisions[invoice.id] = _InvoiceDecision.paid;
                      _extendDueDateIds.remove(invoice.id);
                    });
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      color: isMarkedPaid
                          ? AppConstants.primary
                          : const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isMarkedPaid
                            ? AppConstants.primary
                            : const Color(0xFFBBF7D0),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              size: 16,
                              color:
                                  isMarkedPaid ? Colors.white : AppConstants.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Yes, Paid',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: isMarkedPaid
                                    ? Colors.white
                                    : AppConstants.primaryDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _decisions[invoice.id] = _InvoiceDecision.stillPending;
                    });
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      color: isMarkedPending
                          ? const Color(0xFFD97706)
                          : const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isMarkedPending
                            ? const Color(0xFFD97706)
                            : const Color(0xFFFDE68A),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.hourglass_top_rounded,
                              size: 16,
                              color: isMarkedPending
                                  ? Colors.white
                                  : const Color(0xFFB45309),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Still Pending',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: isMarkedPending
                                    ? Colors.white
                                    : const Color(0xFFB45309),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Ghosted / Unpaid Closure Options
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _decisions[invoice.id] = _InvoiceDecision.cancelled;
                      _extendDueDateIds.remove(invoice.id);
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    decoration: BoxDecoration(
                      color: isMarkedCancelled ? AppConstants.slate700 : AppConstants.slate50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isMarkedCancelled ? AppConstants.slate700 : AppConstants.slate200,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.block_rounded,
                          size: 13,
                          color: isMarkedCancelled ? Colors.white : AppConstants.slate600,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Cancel (Void)',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isMarkedCancelled ? Colors.white : AppConstants.slate600,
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
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _decisions[invoice.id] = _InvoiceDecision.writtenOff;
                      _extendDueDateIds.remove(invoice.id);
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    decoration: BoxDecoration(
                      color: isMarkedWrittenOff ? const Color(0xFFBE123C) : const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isMarkedWrittenOff ? const Color(0xFFBE123C) : const Color(0xFFFECDD3),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 13,
                          color: isMarkedWrittenOff ? Colors.white : const Color(0xFFBE123C),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Write Off (Bad Debt)',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isMarkedWrittenOff ? Colors.white : const Color(0xFFBE123C),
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

          // Helpful Follow-Up Actions when marked Still Pending
          if (isMarkedPending) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        if (isExtended) {
                          _extendDueDateIds.remove(invoice.id);
                        } else {
                          _extendDueDateIds.add(invoice.id);
                        }
                      });
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 7),
                      decoration: BoxDecoration(
                        color: isExtended
                            ? const Color(0xFFEFF6FF)
                            : AppConstants.slate50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isExtended
                              ? const Color(0xFF93C5FD)
                              : AppConstants.slate200,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isExtended
                                ? Icons.event_available_rounded
                                : Icons.update_rounded,
                            size: 14,
                            color: isExtended
                                ? const Color(0xFF2563EB)
                                : AppConstants.slate600,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              isExtended ? 'Extended +7 Days' : 'Extend +7 Days',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isExtended
                                    ? const Color(0xFF2563EB)
                                    : AppConstants.slate600,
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
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: () => _sendWhatsAppReminder(invoice),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBBF7D0)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.send_rounded,
                              size: 13, color: AppConstants.primary),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Remind Client',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.primaryDark,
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
          ],
        ],
      ),
    );
  }
}
