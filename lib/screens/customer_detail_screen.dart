import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/constants.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../services/supabase_service.dart';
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
  List<Invoice> _customerInvoices = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _loadInvoices();
  }

  Future<void> _loadInvoices() async {
    setState(() => _isLoading = true);
    final allInvoices = await SupabaseService.getInvoices();
    final filtered = allInvoices.where((inv) {
      return inv.customerName.toLowerCase().trim() == _customer.name.toLowerCase().trim();
    }).toList();

    if (mounted) {
      setState(() {
        _customerInvoices = filtered;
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
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          _customer.name,
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: AppConstants.slate900,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.red),
            onPressed: () async {
              final nav = Navigator.of(context);
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Delete Customer'),
                  content: const Text('Are you sure you want to delete this customer record?'),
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
                await SupabaseService.deleteCustomer(_customer.id);
                if (mounted) nav.pop(true);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Customer Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppConstants.slate200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: AppConstants.primaryLight,
                      radius: 24,
                      child: Text(
                        _customer.name.isNotEmpty ? _customer.name[0].toUpperCase() : 'C',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w900,
                          color: AppConstants.primaryDark,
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
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppConstants.slate900,
                            ),
                          ),
                          if (_customer.companyName != null && _customer.companyName!.isNotEmpty)
                            Text(
                              _customer.companyName!,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                color: AppConstants.slate500,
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
                      const Icon(Icons.call_outlined, size: 16, color: AppConstants.slate500),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_customer.phone!, style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate800), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (_customer.email != null && _customer.email!.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(Icons.email_outlined, size: 16, color: AppConstants.slate500),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_customer.email!, style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate800), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (_customer.address != null && _customer.address!.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 16, color: AppConstants.slate500),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_customer.address!, style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],

                const Divider(height: 20),

                // Quick Communication Actions
                Row(
                  children: [
                    if (_customer.phone != null && _customer.phone!.isNotEmpty) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            final uri = Uri.parse('tel:${_customer.phone}');
                            launchUrl(uri);
                          },
                          icon: const Icon(Icons.phone, size: 16, color: AppConstants.primary),
                          label: const Text('Call Phone', style: TextStyle(color: AppConstants.primary, fontSize: 12)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            final cleanPhone = _customer.phone!.replaceAll(RegExp(r'[^0-9]'), '');
                            final uri = Uri.parse('https://wa.me/$cleanPhone');
                            launchUrl(uri, mode: LaunchMode.externalApplication);
                          },
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                          icon: const Icon(Icons.chat, size: 16, color: Colors.white),
                          label: const Text('WhatsApp', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          if (_writtenOffInvoices.isNotEmpty || _overdueInvoices.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _writtenOffInvoices.isNotEmpty ? const Color(0xFFFFF1F2) : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _writtenOffInvoices.isNotEmpty ? const Color(0xFFFECDD3) : const Color(0xFFFDE68A),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 20,
                    color: _writtenOffInvoices.isNotEmpty ? const Color(0xFFBE123C) : const Color(0xFFB45309),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _writtenOffInvoices.isNotEmpty
                              ? 'Payment Risk Alert: ${_writtenOffInvoices.length} Bad Debt Invoice${_writtenOffInvoices.length > 1 ? 's' : ''} (${AppConstants.formatNaira(_writtenOffTotal)})'
                              : 'Overdue Notice: ${_overdueInvoices.length} Overdue Invoice${_overdueInvoices.length > 1 ? 's' : ''}',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: _writtenOffInvoices.isNotEmpty ? const Color(0xFF9F1239) : const Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _writtenOffInvoices.isNotEmpty
                              ? 'Consider requiring upfront deposit or full payment before delivering new work.'
                              : 'Follow up on overdue invoices before extending further credit.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: _writtenOffInvoices.isNotEmpty ? const Color(0xFFBE123C) : const Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // Billing Metrics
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
                      Text('TOTAL BILLED', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(AppConstants.formatNaira(_totalBilled), style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.w900, color: AppConstants.slate900)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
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
                      Text('BALANCE DUE', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          AppConstants.formatNaira(_balanceDue),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: _balanceDue > 0 ? const Color(0xFFB45309) : AppConstants.primaryDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Quick Create Actions
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final res = await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => CreateInvoiceScreen(preselectedCustomer: _customer)),
                    );
                    if (res == true) _loadInvoices();
                  },
                  icon: const Icon(Icons.add, size: 16, color: Colors.white),
                  label: const Text('New Invoice', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final res = await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => CreateQuotationScreen(preselectedCustomer: _customer)),
                    );
                    if (res == true) _loadInvoices();
                  },
                  icon: const Icon(Icons.request_quote, size: 16, color: AppConstants.primary),
                  label: const Text('New Quote', style: TextStyle(color: AppConstants.primary, fontSize: 12, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppConstants.primary),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Customer Invoices',
                  style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.w800, color: AppConstants.slate900),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_customerInvoices.length} invoices',
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
              ),
            ],
          ),

          const SizedBox(height: 12),

          if (_isLoading) ...[
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppConstants.primary))),
          ] else if (_customerInvoices.isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppConstants.slate200),
              ),
              child: Column(
                children: [
                  Text('No invoices for this customer yet', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const CreateInvoiceScreen()),
                      );
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: AppConstants.primary),
                    icon: const Icon(Icons.add, color: Colors.white, size: 16),
                    label: const Text('Create First Invoice', style: TextStyle(color: Colors.white)),
                  ),
                ],
              ),
            ),
          ] else ...[
            ..._customerInvoices.map((inv) => Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: AppConstants.slate200),
                  ),
                  child: ListTile(
                    title: Text(inv.invoiceNumber, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text('${AppConstants.formatDate(inv.createdAt)} • ${inv.items.length} items', style: GoogleFonts.plusJakartaSans(fontSize: 11)),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(inv.formatAmount(inv.totalAmount), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w900, fontSize: 14)),
                        Text(
                          inv.isPaid
                              ? 'PAID'
                              : inv.isCancelled
                                  ? 'CANCELLED'
                                  : inv.isWrittenOff
                                      ? 'BAD DEBT'
                                      : inv.isOverdue
                                          ? 'OVERDUE'
                                          : 'PENDING',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: inv.isPaid
                                ? AppConstants.primaryDark
                                : inv.isCancelled
                                    ? AppConstants.slate600
                                    : inv.isWrittenOff || inv.isOverdue
                                        ? const Color(0xFFBE123C)
                                        : const Color(0xFFB45309),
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
                )),
          ],

          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
