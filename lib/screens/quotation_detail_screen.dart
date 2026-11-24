import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../models/quotation.dart';
import '../services/supabase_service.dart';
import 'invoice_detail_screen.dart';

class QuotationDetailScreen extends StatefulWidget {
  final Quotation quotation;

  const QuotationDetailScreen({super.key, required this.quotation});

  @override
  State<QuotationDetailScreen> createState() => _QuotationDetailScreenState();
}

class _QuotationDetailScreenState extends State<QuotationDetailScreen> {
  late Quotation _quotation;
  bool _isConverting = false;

  @override
  void initState() {
    super.initState();
    _quotation = widget.quotation;
  }

  Future<void> _handleConvertToInvoice() async {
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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: ${e.toString().replaceAll('Exception: ', '')}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isConverting = false);
    }
  }

  Future<void> _handleShareWhatsApp() async {
    final profile = await SupabaseService.getUserProfile();
    final message = '''
*QUOTATION / PRICE ESTIMATE*
*Quotation No:* ${_quotation.quotationNumber}
*For:* ${_quotation.customerName}
*Date:* ${AppConstants.formatDate(_quotation.createdAt)}

*ITEMS:*
${_quotation.items.map((i) => "• ${i.description} (x${i.quantity}) - ${AppConstants.formatNaira(i.total)}").join("\n")}

*Subtotal:* ${AppConstants.formatNaira(_quotation.subTotal)}
${_quotation.vatEnabled ? "*VAT (7.5%):* ${AppConstants.formatNaira(_quotation.vatAmount)}\n" : ""}*TOTAL ESTIMATED:* *${AppConstants.formatNaira(_quotation.totalAmount)}*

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
  }

  @override
  Widget build(BuildContext context) {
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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Status', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                    const SizedBox(height: 4),
                    Text(
                      _quotation.isConverted ? 'Converted to Invoice' : 'Sent / Active',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: _quotation.isConverted ? AppConstants.primaryDark : const Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
                Text(
                  AppConstants.formatNaira(_quotation.totalAmount),
                  style: GoogleFonts.plusJakartaSans(fontSize: 20, fontWeight: FontWeight.w900, color: AppConstants.slate900),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Customer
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
                Text('CUSTOMER DETAILS',
                    style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                const SizedBox(height: 8),
                Text(_quotation.customerName,
                    style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.bold, color: AppConstants.slate900)),
                if (_quotation.customerPhone != null) ...[
                  const SizedBox(height: 4),
                  Text('📞 ${_quotation.customerPhone}', style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate700)),
                ],
                if (_quotation.customerAddress != null) ...[
                  const SizedBox(height: 4),
                  Text('📍 ${_quotation.customerAddress}', style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate700)),
                ],
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Line items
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
                Text('QUOTED ITEMS',
                    style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                const SizedBox(height: 12),
                for (final item in _quotation.items) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.description,
                                style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.bold, color: AppConstants.slate800)),
                            Text('${item.quantity} × ${AppConstants.formatNaira(item.unitPrice)}',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500)),
                          ],
                        ),
                      ),
                      Text(AppConstants.formatNaira(item.total),
                          style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: AppConstants.slate900)),
                    ],
                  ),
                  const Divider(height: 16),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Subtotal', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500)),
                    Text(AppConstants.formatNaira(_quotation.subTotal),
                        style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.slate800)),
                  ],
                ),
                if (_quotation.vatEnabled) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('VAT (7.5%)', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.primaryDark)),
                      Text(AppConstants.formatNaira(_quotation.vatAmount),
                          style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppConstants.primaryDark)),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Action Buttons
          if (!_quotation.isConverted) ...[
            ElevatedButton.icon(
              onPressed: _isConverting ? null : _handleConvertToInvoice,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.primary,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: _isConverting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.transform, color: Colors.white),
              label: Text(
                _isConverting ? 'Converting...' : 'Convert to Official Invoice',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.white),
              ),
            ),
            const SizedBox(height: 12),
          ],

          OutlinedButton.icon(
            onPressed: _handleShareWhatsApp,
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFF25D366), width: 1.5),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.share, color: Color(0xFF25D366)),
            label: Text(
              'Share via WhatsApp',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: const Color(0xFF25D366)),
            ),
          ),

          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
