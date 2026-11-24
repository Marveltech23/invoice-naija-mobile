import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../services/supabase_service.dart';
import 'create_invoice_screen.dart';
import 'invoice_detail_screen.dart';
import 'login_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  UserProfile? _profile;
  List<Invoice> _invoices = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final profile = await SupabaseService.getUserProfile();
    final invoices = await SupabaseService.getInvoices();
    if (mounted) {
      setState(() {
        _profile = profile;
        _invoices = invoices;
        _isLoading = false;
      });
    }
  }

  double get _totalBilled => _invoices.fold(0.0, (acc, inv) => acc + inv.totalAmount);
  int get _paidCount => _invoices.where((i) => i.status.toLowerCase() == 'paid').length;

  @override
  Widget build(BuildContext context) {
    final profile = _profile;

    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Row(
          children: [
            if (profile?.logoUrl != null && profile!.logoUrl!.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  profile.logoUrl!,
                  width: 34,
                  height: 34,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppConstants.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.business, color: Colors.white, size: 20),
                  ),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppConstants.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.receipt_long, color: Colors.white, size: 20),
              ),
            const SizedBox(width: 10),
            Text(
              profile?.businessName ?? AppConstants.appName,
              style: GoogleFonts.plusJakartaSans(
                color: AppConstants.slate900,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: AppConstants.slate500),
            onPressed: () async {
              final nav = Navigator.of(context);
              await SupabaseService.signOut();
              if (mounted) {
                nav.pushReplacement(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              }
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppConstants.primary))
          : RefreshIndicator(
              onRefresh: _loadData,
              color: AppConstants.primary,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // 1. Plan Status & Entitlement Badge
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppConstants.slate200),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Subscription & Access',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppConstants.slate500,
                              ),
                            ),
                            if (profile != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: profile.isUnlimited
                                      ? AppConstants.primaryLight
                                      : AppConstants.slate100,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: profile.isUnlimited
                                        ? AppConstants.primary.withValues(alpha: 0.4)
                                        : AppConstants.slate200,
                                  ),
                                ),
                                child: Text(
                                  profile.isUnlimited
                                      ? '👑 Pro Unlimited'
                                      : profile.unitsPurchasedTotal > 0
                                          ? '⚡ ${profile.paymentUnits} Units'
                                          : 'Free Starter (3 Units)',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: profile.isUnlimited
                                        ? AppConstants.primaryDark
                                        : AppConstants.slate700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (profile != null && profile.isStarter) ...[
                          Text(
                            '${_invoices.length} of 3 Free Invoices Used',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppConstants.slate900,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (_invoices.length / 3).clamp(0.0, 1.0),
                              backgroundColor: AppConstants.slate100,
                              color: _invoices.length >= 3 ? Colors.red : AppConstants.primary,
                              minHeight: 6,
                            ),
                          ),
                          if (_invoices.length >= 3) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Limit reached. Upgrade to Pro for unlimited invoices.',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                color: AppConstants.errorRed,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ] else ...[
                          Text(
                            'Unlimited commercial invoices & official receipts active.',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              color: AppConstants.slate700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 2. High-Level Metrics
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppConstants.slate200),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Total Billed',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(AppConstants.formatNaira(_totalBilled),
                                    style: GoogleFonts.plusJakartaSans(fontSize: 17, fontWeight: FontWeight.w800, color: AppConstants.slate900)),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppConstants.slate200),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Invoices',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              Text('${_invoices.length} ($_paidCount Paid)',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 17, fontWeight: FontWeight.w800, color: AppConstants.primary)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // 3. Invoices List Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Recent Invoices',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.slate900,
                        ),
                      ),
                      Text(
                        '${_invoices.length} total',
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  if (_invoices.isEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppConstants.slate200),
                      ),
                      child: Column(
                        children: [
                          Icon(Icons.description_outlined, size: 48, color: AppConstants.slate500.withValues(alpha: 0.5)),
                          const SizedBox(height: 12),
                          Text(
                            'No invoices yet',
                            style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: AppConstants.slate800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tap the button below to generate your first professional invoice.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    ..._invoices.map((inv) => _buildInvoiceCard(inv)),
                  ],
                ],
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppConstants.primary,
        onPressed: () async {
          final res = await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CreateInvoiceScreen()),
          );
          if (res == true) _loadData();
        },
        icon: const Icon(Icons.add, color: Colors.white),
        label: Text(
          'New Invoice',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildInvoiceCard(Invoice inv) {
    final isPaid = inv.status.toLowerCase() == 'paid';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppConstants.slate200),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final res = await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => InvoiceDetailScreen(invoice: inv, profile: _profile),
            ),
          );
          if (res == true) _loadData();
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: isPaid ? AppConstants.primaryLight : AppConstants.slate100,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isPaid ? Icons.check_circle : Icons.schedule,
                  color: isPaid ? AppConstants.primary : AppConstants.slate500,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          inv.customerName,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppConstants.slate900,
                          ),
                        ),
                        Text(
                          inv.formatAmount(inv.totalAmount),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.slate900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          inv.invoiceNumber,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: AppConstants.slate500,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: isPaid ? Colors.green.shade50 : Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isPaid ? Colors.green.shade200 : Colors.amber.shade200,
                            ),
                          ),
                          child: Text(
                            inv.status.toUpperCase(),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: isPaid ? Colors.green.shade700 : Colors.amber.shade800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
