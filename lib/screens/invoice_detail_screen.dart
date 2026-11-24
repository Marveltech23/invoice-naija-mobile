import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../models/user_profile.dart';
import '../services/pdf_generator_service.dart';
import '../services/supabase_service.dart';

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
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    _invoice = widget.invoice;
  }

  Future<void> _shareOnWhatsApp() async {
    setState(() => _isSharing = true);
    try {
      final prof = widget.profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        await PdfGeneratorService.shareInvoiceViaWhatsApp(
          invoice: _invoice,
          profile: prof,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error sharing invoice: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _printOrDownload() async {
    try {
      final prof = widget.profile ?? await SupabaseService.getUserProfile();
      if (prof != null) {
        await PdfGeneratorService.printInvoice(
          invoice: _invoice,
          profile: prof,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error rendering PDF: $e')),
        );
      }
    }
  }

  Future<void> _toggleStatus() async {
    final newStatus = _invoice.status.toLowerCase() == 'paid' ? 'pending' : 'paid';
    await SupabaseService.updateInvoiceStatus(_invoice.id, newStatus);
    setState(() {
      _invoice = Invoice(
        id: _invoice.id,
        invoiceNumber: _invoice.invoiceNumber,
        customerName: _invoice.customerName,
        customerPhone: _invoice.customerPhone,
        customerAddress: _invoice.customerAddress,
        items: _invoice.items,
        subTotal: _invoice.subTotal,
        vatEnabled: _invoice.vatEnabled,
        vatAmount: _invoice.vatAmount,
        totalAmount: _invoice.totalAmount,
        status: newStatus,
        dueDate: _invoice.dueDate,
        createdAt: _invoice.createdAt,
        bankName: _invoice.bankName,
        accountNumber: _invoice.accountNumber,
        accountName: _invoice.accountName,
        notes: _invoice.notes,
        editCount: _invoice.editCount,
        userId: _invoice.userId,
        businessProfileId: _invoice.businessProfileId,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final isPaid = _invoice.status.toLowerCase() == 'paid';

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
                    InkWell(
                      onTap: _toggleStatus,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: isPaid ? Colors.green.shade50 : Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: isPaid ? Colors.green.shade200 : Colors.amber.shade200),
                        ),
                        child: Row(
                          children: [
                            Icon(isPaid ? Icons.check_circle : Icons.schedule, size: 14, color: isPaid ? Colors.green.shade700 : Colors.amber.shade800),
                            const SizedBox(width: 4),
                            Text(
                              isPaid ? 'PAID (Tap to change)' : 'PENDING (Tap to Mark Paid)',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: isPaid ? Colors.green.shade700 : Colors.amber.shade800,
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
                        onPressed: _isSharing ? null : _shareOnWhatsApp,
                        icon: const Icon(Icons.share, size: 18, color: Colors.white),
                        label: Text(
                          _isSharing ? 'Preparing...' : 'Send WhatsApp',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366), // WhatsApp Green
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          elevation: 0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _printOrDownload,
                        icon: const Icon(Icons.print, size: 18, color: AppConstants.slate900),
                        label: Text(
                          'View PDF',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppConstants.slate900),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          side: const BorderSide(color: AppConstants.slate200),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 2. Invoice Document Preview Card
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
                // Top Meta
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('INVOICED TO', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                        const SizedBox(height: 2),
                        Text(_invoice.customerName, style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.bold, color: AppConstants.slate900)),
                        if (_invoice.customerPhone != null)
                          Text(_invoice.customerPhone!, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500)),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('TOTAL DUE', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                        const SizedBox(height: 2),
                        Text(AppConstants.formatNaira(_invoice.totalAmount),
                            style: GoogleFonts.plusJakartaSans(fontSize: 17, fontWeight: FontWeight.w900, color: AppConstants.primary)),
                      ],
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
                                Text('${item.quantity} x ${AppConstants.formatNaira(item.unitPrice)}',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                              ],
                            ),
                          ),
                          Text(AppConstants.formatNaira(item.total),
                              style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.slate900)),
                        ],
                      ),
                    )),

                const SizedBox(height: 14),
                const Divider(color: AppConstants.slate200),
                const SizedBox(height: 10),

                // Financial Summary
                _buildSummaryRow('Subtotal', AppConstants.formatNaira(_invoice.subTotal)),
                if (_invoice.vatEnabled) ...[
                  const SizedBox(height: 6),
                  _buildSummaryRow('VAT (7.5%)', AppConstants.formatNaira(_invoice.vatAmount), color: AppConstants.primaryDark),
                ],
                const SizedBox(height: 8),
                _buildSummaryRow('Total Amount', AppConstants.formatNaira(_invoice.totalAmount), isTotal: true),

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

  Widget _buildSummaryRow(String label, String value, {bool isTotal = false, Color? color}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: GoogleFonts.plusJakartaSans(
                fontSize: isTotal ? 14 : 12,
                fontWeight: isTotal ? FontWeight.bold : FontWeight.w500,
                color: isTotal ? AppConstants.slate900 : AppConstants.slate500)),
        Text(value,
            style: GoogleFonts.plusJakartaSans(
                fontSize: isTotal ? 16 : 12,
                fontWeight: isTotal ? FontWeight.w900 : FontWeight.bold,
                color: color ?? (isTotal ? AppConstants.primary : AppConstants.slate900))),
      ],
    );
  }
}
