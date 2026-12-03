import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/local_cache_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../widgets/network_error_dialog.dart';
import 'create_invoice_screen.dart';
import 'create_quotation_screen.dart';
import 'invoice_detail_screen.dart';

class CustomerDetailScreen extends StatefulWidget {
  final Customer customer;

  const CustomerDetailScreen({super.key, required this.customer});

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  late Customer _customer;
  UserProfile? _profile;
  WorkspaceSummary? _activeWorkspace;
  List<Invoice> _customerInvoices = [];
  bool _isLoading = true;

  String? get _currentUserId => SupabaseService.currentUser?.id;
  String? get _customerCreatorId => _customer.createdBy ?? _customer.userId;

  bool get _isRestrictedPendingWorkspace =>
      _activeWorkspace == null && (_profile?.isInvitedTeamMember == true);

  bool get _canEditCustomer => _activeWorkspace != null
      ? _activeWorkspace!.canEditCustomer(_customerCreatorId, _currentUserId)
      : !_isRestrictedPendingWorkspace;

  bool get _canManageInvoices => _activeWorkspace != null
      ? (_activeWorkspace!.canManageInvoices || _activeWorkspace!.canManageAllInvoices)
      : !_isRestrictedPendingWorkspace;

  bool get _canManageQuotations => _activeWorkspace != null
      ? (_activeWorkspace!.canManageQuotations || _activeWorkspace!.canManageAllQuotations)
      : !_isRestrictedPendingWorkspace;

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    final userId = SupabaseService.currentUser?.id ?? '';
    _profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _loadInvoices();
  }

  Future<void> _loadInvoices() async {
    setState(() => _isLoading = true);
    final results = await Future.wait<dynamic>([
      SupabaseService.getInvoices(),
      WorkspaceService.getActiveWorkspace().catchError((_) => _activeWorkspace),
      SupabaseService.getUserProfile(),
    ]);
    final allInvoices = results[0] as List<Invoice>;
    final ws = results[1] as WorkspaceSummary?;
    final profile = results[2] as UserProfile?;
    final filtered = allInvoices.where((inv) {
      return inv.customerName.toLowerCase().trim() == _customer.name.toLowerCase().trim();
    }).toList();

    if (mounted) {
      setState(() {
        _customerInvoices = filtered;
        _activeWorkspace = ws;
        _profile = profile;
        _isLoading = false;
      });
    }
  }

  double get _totalBilled => _customerInvoices
      .where((inv) => !inv.isCancelled)
      .fold(0.0, (acc, inv) => acc + inv.totalAmount);
  double get _balanceDue => _customerInvoices
      .where((inv) => inv.isOpenUnpaid)
      .fold(0.0, (acc, inv) => acc + (inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount - inv.amountPaid));
  List<Invoice> get _writtenOffInvoices => _customerInvoices.where((inv) => inv.isWrittenOff).toList();
  List<Invoice> get _overdueInvoices => _customerInvoices.where((inv) => inv.isOverdue).toList();
  double get _writtenOffTotal => _writtenOffInvoices.fold(0.0, (acc, inv) => acc + (inv.totalAmount - inv.amountPaid));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          _customer.name,
          style: GoogleFonts.figtree(
            fontWeight: FontWeight.w800,
            fontSize: 20,
            letterSpacing: -0.3,
            color: AppColors.ink,
          ),
        ),
        actions: [
          if (_canEditCustomer)
            IconButton(
              icon: const Icon(Icons.delete_rounded, color: AppColors.danger),
              onPressed: () async {
                final nav = Navigator.of(context);
                final messenger = ScaffoldMessenger.of(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text('Delete client', style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink)),
                    content: Text('Are you sure you want to delete this client record?', style: GoogleFonts.figtree(color: AppColors.muted)),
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
                    await SupabaseService.deleteCustomer(_customer.id);
                    if (mounted) nav.pop(true);
                  } catch (e, st) {
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(NetworkErrorHelper.getFriendlyMessage(
                            e,
                            stackTrace: st,
                            context: 'delete_customer',
                            fallbackMessage: 'Unable to delete client right now.',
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
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: AppTheme.flatCard(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: AppColors.primaryTint,
                      radius: 24,
                      child: Text(
                        _customer.name.isNotEmpty ? _customer.name[0].toUpperCase() : 'C',
                        style: GoogleFonts.figtree(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDeep,
                          fontSize: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _customer.name,
                            style: GoogleFonts.figtree(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          if (_customer.companyName != null && _customer.companyName!.isNotEmpty)
                            Text(
                              _customer.companyName!,
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                color: AppColors.muted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_customer.phone != null && _customer.phone!.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(Icons.call_rounded, size: 16, color: AppColors.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_customer.phone!, style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (_customer.email != null && _customer.email!.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(Icons.email_rounded, size: 16, color: AppColors.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_customer.email!, style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (_customer.address != null && _customer.address!.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(Icons.location_on_rounded, size: 16, color: AppColors.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_customer.address!, style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.ink)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],

                if (_customer.phone != null && _customer.phone!.isNotEmpty) ...[
                  const Divider(height: 20, color: AppColors.border),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            final uri = Uri.parse('tel:${_customer.phone}');
                            launchUrl(uri);
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.phone_rounded, size: 16, color: AppColors.ink),
                          label: Text('Call', style: GoogleFonts.figtree(color: AppColors.ink, fontSize: 13, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            final cleanPhone = _customer.phone!.replaceAll(RegExp(r'[^0-9]'), '');
                            final uri = Uri.parse('https://wa.me/$cleanPhone');
                            launchUrl(uri, mode: LaunchMode.externalApplication);
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            side: const BorderSide(color: AppColors.primaryTintBorder),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.chat_rounded, size: 16, color: AppColors.primaryDeep),
                          label: Text('WhatsApp', style: GoogleFonts.figtree(color: AppColors.primaryDeep, fontSize: 13, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 12),

          if (_writtenOffInvoices.isNotEmpty || _overdueInvoices.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _writtenOffInvoices.isNotEmpty ? AppColors.dangerTint : AppColors.warningTint,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _writtenOffInvoices.isNotEmpty ? AppColors.dangerBorder : AppColors.warningBorder,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 20,
                    color: _writtenOffInvoices.isNotEmpty ? AppColors.danger : AppColors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _writtenOffInvoices.isNotEmpty
                              ? 'Payment risk: ${_writtenOffInvoices.length} bad debt invoice${_writtenOffInvoices.length > 1 ? 's' : ''} (${AppConstants.formatNaira(_writtenOffTotal)})'
                              : 'Overdue: ${_overdueInvoices.length} overdue invoice${_overdueInvoices.length > 1 ? 's' : ''}',
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _writtenOffInvoices.isNotEmpty ? AppColors.dangerDark : AppColors.warningDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _writtenOffInvoices.isNotEmpty
                              ? 'Consider requiring upfront payment before delivering new work.'
                              : 'Follow up on overdue invoices before extending further credit.',
                          style: GoogleFonts.figtree(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: _writtenOffInvoices.isNotEmpty ? AppColors.dangerDark : AppColors.warningDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: AppTheme.flatCard(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total billed', style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(AppConstants.formatNaira(_totalBilled), style: GoogleFonts.figtree(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: AppColors.ink)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: AppTheme.flatCard(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Balance due', style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          AppConstants.formatNaira(_balanceDue),
                          style: GoogleFonts.figtree(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: _balanceDue > 0 ? AppColors.warningDark : AppColors.primaryDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          if (_canManageInvoices || _canManageQuotations) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (_canManageInvoices)
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        final res = await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => CreateInvoiceScreen(preselectedCustomer: _customer)),
                        );
                        if (res == true) _loadInvoices();
                      },
                      icon: const Icon(Icons.add_rounded, size: 18, color: AppColors.white),
                      label: Text('New invoice', style: GoogleFonts.figtree(color: AppColors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.white,
                        elevation: 0,
                        minimumSize: const Size(0, 52),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                if (_canManageInvoices && _canManageQuotations) const SizedBox(width: 12),
                if (_canManageQuotations)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final res = await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => CreateQuotationScreen(preselectedCustomer: _customer)),
                        );
                        if (res == true) _loadInvoices();
                      },
                      icon: const Icon(Icons.request_quote_rounded, size: 18, color: AppColors.ink),
                      label: Text('New quote', style: GoogleFonts.figtree(color: AppColors.ink, fontSize: 14, fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 52),
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 20),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Invoices',
                  style: GoogleFonts.figtree(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_customerInvoices.length} total',
                style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
              ),
            ],
          ),

          const SizedBox(height: 12),

          if (_isLoading) ...[
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.primary))),
          ] else if (_customerInvoices.isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(24),
              decoration: AppTheme.flatCard(),
              child: Column(
                children: [
                  Text('No invoices for this client yet.', textAlign: TextAlign.center, style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink)),
                  if (_canManageInvoices) ...[
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => CreateInvoiceScreen(preselectedCustomer: _customer)),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.white,
                        minimumSize: const Size(0, 48),
                      ),
                      icon: const Icon(Icons.add_rounded, color: AppColors.white, size: 18),
                      label: Text('Create first invoice', style: GoogleFonts.figtree(color: AppColors.white, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ],
              ),
            ),
          ] else ...[
            ..._customerInvoices.map((inv) {
              final statusBg = inv.isPaid
                  ? AppColors.primaryTint
                  : inv.isCancelled
                      ? AppColors.surfaceMuted
                      : inv.isWrittenOff || inv.isOverdue
                          ? AppColors.dangerTint
                          : AppColors.warningTint;
              final statusFg = inv.isPaid
                  ? AppColors.primaryDeep
                  : inv.isCancelled
                      ? AppColors.muted
                      : inv.isWrittenOff || inv.isOverdue
                          ? AppColors.dangerDark
                          : AppColors.warningDark;
              final statusText = inv.isPaid
                  ? 'PAID'
                  : inv.isCancelled
                      ? 'CANCELLED'
                      : inv.isWrittenOff
                          ? 'BAD DEBT'
                          : inv.isOverdue
                              ? 'OVERDUE'
                              : 'PENDING';
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: AppTheme.flatCard(),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  title: Text(inv.invoiceNumber, style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink)),
                  subtitle: Text('${AppConstants.formatDate(inv.createdAt)} · ${inv.items.length} items', style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(inv.formatAmount(inv.totalAmount), style: GoogleFonts.figtree(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.ink)),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: AppTheme.statusChip(background: statusBg),
                        child: Text(
                          statusText,
                          style: GoogleFonts.figtree(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: statusFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => InvoiceDetailScreen(invoice: inv)),
                    );
                  },
                ),
              );
            }),
          ],

          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
