import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/invoice.dart';
import '../services/supabase_service.dart';

class CreateInvoiceScreen extends StatefulWidget {
  const CreateInvoiceScreen({super.key});

  @override
  State<CreateInvoiceScreen> createState() => _CreateInvoiceScreenState();
}

class _CreateInvoiceScreenState extends State<CreateInvoiceScreen> {
  final _customerNameCtrl = TextEditingController();
  final _customerPhoneCtrl = TextEditingController();
  final _customerAddressCtrl = TextEditingController();

  final _bankNameCtrl = TextEditingController();
  final _accountNumberCtrl = TextEditingController();
  final _accountNameCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  final List<InvoiceItem> _items = [
    InvoiceItem(description: '', quantity: 1, unitPrice: 0.0),
  ];

  bool _vatEnabled = false;
  final DateTime _dueDate = DateTime.now().add(const Duration(days: 14));
  bool _isSaving = false;

  double get _subTotal => _items.fold(0.0, (acc, item) => acc + item.total);
  double get _vatAmount => _vatEnabled ? (_subTotal * 0.075) : 0.0;
  double get _totalAmount => _subTotal + _vatAmount;

  void _addItem() {
    setState(() {
      _items.add(InvoiceItem(description: '', quantity: 1, unitPrice: 0.0));
    });
  }

  void _removeItem(int index) {
    if (_items.length > 1) {
      setState(() => _items.removeAt(index));
    }
  }

  Future<void> _handleSave() async {
    final customer = _customerNameCtrl.text.trim();
    if (customer.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter customer name')),
      );
      return;
    }

    final validItems = _items.where((i) => i.description.trim().isNotEmpty && i.unitPrice > 0).toList();
    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least one line item with a price')),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      await SupabaseService.createInvoice(
        customerName: customer,
        customerPhone: _customerPhoneCtrl.text.trim().isEmpty ? null : _customerPhoneCtrl.text.trim(),
        customerAddress: _customerAddressCtrl.text.trim().isEmpty ? null : _customerAddressCtrl.text.trim(),
        items: validItems,
        vatEnabled: _vatEnabled,
        dueDate: _dueDate,
        bankName: _bankNameCtrl.text.trim().isEmpty ? null : _bankNameCtrl.text.trim(),
        accountNumber: _accountNumberCtrl.text.trim().isEmpty ? null : _accountNumberCtrl.text.trim(),
        accountName: _accountNameCtrl.text.trim().isEmpty ? null : _accountNameCtrl.text.trim(),
        notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Invoice generated successfully!'),
            backgroundColor: AppConstants.primary,
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text('Invoice Notice', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold)),
            content: Text(e.toString().replaceAll('Exception:', '').trim()),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK', style: TextStyle(color: AppConstants.primary, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: AppConstants.slate900),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'New Invoice',
          style: GoogleFonts.plusJakartaSans(
            color: AppConstants.slate900,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Client Card
          _buildCard(
            title: 'Customer Details',
            icon: Icons.person_outline,
            child: Column(
              children: [
                _buildField('Customer / Company Name *', _customerNameCtrl, hint: 'e.g. Dangote Cement, Marveltech'),
                const SizedBox(height: 12),
                _buildField('Customer Phone (for WhatsApp)', _customerPhoneCtrl, hint: 'e.g. 08012345678', keyboardType: TextInputType.phone),
                const SizedBox(height: 12),
                _buildField('Customer Address', _customerAddressCtrl, hint: 'e.g. Victoria Island, Lagos'),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 2. Line Items Card
          _buildCard(
            title: 'Line Items',
            icon: Icons.format_list_bulleted,
            child: Column(
              children: [
                ..._items.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final item = entry.value;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppConstants.slate50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppConstants.slate200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('Item #${idx + 1}',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: AppConstants.slate700)),
                            const Spacer(),
                            if (_items.length > 1)
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () => _removeItem(idx),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          initialValue: item.description,
                          style: GoogleFonts.plusJakartaSans(fontSize: 13),
                          decoration: InputDecoration(
                            labelText: 'Description',
                            hintText: 'e.g. Web Design, Consultation, Supply',
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                          ),
                          onChanged: (val) => setState(() => item.description = val),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                initialValue: '${item.quantity}',
                                keyboardType: TextInputType.number,
                                style: GoogleFonts.plusJakartaSans(fontSize: 13),
                                decoration: InputDecoration(
                                  labelText: 'Qty',
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                                ),
                                onChanged: (val) {
                                  final q = int.tryParse(val) ?? 1;
                                  setState(() => item.quantity = q > 0 ? q : 1);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 5,
                              child: TextFormField(
                                initialValue: item.unitPrice == 0.0 ? '' : '${item.unitPrice}',
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                style: GoogleFonts.plusJakartaSans(fontSize: 13),
                                decoration: InputDecoration(
                                  labelText: 'Unit Price (₦)',
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
                                ),
                                onChanged: (val) {
                                  final p = double.tryParse(val) ?? 0.0;
                                  setState(() => item.unitPrice = p);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            'Item Total: ${AppConstants.formatNaira(item.total)}',
                            style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate900),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                OutlinedButton.icon(
                  onPressed: _addItem,
                  icon: const Icon(Icons.add, size: 18, color: AppConstants.primary),
                  label: Text('Add Another Item', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.primary)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppConstants.primary),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 3. Nigerian VAT (7.5%)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppConstants.slate200),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_balance, color: AppConstants.primary, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nigerian Statutory VAT (7.5%)',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppConstants.slate900)),
                      Text('Calculates FIRS 7.5% Value Added Tax',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                    ],
                  ),
                ),
                Switch(
                  value: _vatEnabled,
                  activeThumbColor: AppConstants.primary,
                  onChanged: (val) => setState(() => _vatEnabled = val),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 4. Payment & Bank Account
          _buildCard(
            title: 'Bank Payment Details',
            icon: Icons.payment,
            child: Column(
              children: [
                _buildField('Bank Name', _bankNameCtrl, hint: 'e.g. Zenith Bank, GTBank, OPay'),
                const SizedBox(height: 10),
                _buildField('Account Number', _accountNumberCtrl, hint: 'e.g. 1023456789', keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                _buildField('Account Name', _accountNameCtrl, hint: 'e.g. Marvab Technologies Limited'),
                const SizedBox(height: 10),
                _buildField('Additional Notes / Terms', _notesCtrl, hint: 'e.g. Payment due within 14 days'),
              ],
            ),
          ),

          const SizedBox(height: 100), // padding for bottom bar
        ],
      ),
      bottomSheet: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, -4)),
          ],
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Subtotal: ${AppConstants.formatNaira(_subTotal)}',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500)),
                      if (_vatEnabled)
                        Text('+ VAT: ${AppConstants.formatNaira(_vatAmount)}',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.primaryDark, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('TOTAL DUE',
                          style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                      Text(AppConstants.formatNaira(_totalAmount),
                          style: GoogleFonts.plusJakartaSans(fontSize: 18, fontWeight: FontWeight.w900, color: AppConstants.slate900)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _handleSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.primary,
                    disabledBackgroundColor: AppConstants.primary.withValues(alpha: 0.5),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _isSaving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : Text('Generate & Save Invoice',
                          style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCard({required String title, required IconData icon, required Widget child}) {
    return Container(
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
              Icon(icon, size: 18, color: AppConstants.primary),
              const SizedBox(width: 8),
              Text(title, style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.bold, color: AppConstants.slate900)),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _buildField(String label, TextEditingController ctrl, {String? hint, TextInputType? keyboardType}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w700, color: AppConstants.slate700)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          keyboardType: keyboardType,
          style: GoogleFonts.plusJakartaSans(fontSize: 13),
          decoration: InputDecoration(
            hintText: hint,
            filled: true,
            fillColor: AppConstants.slate50,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.primary)),
          ),
        ),
      ],
    );
  }
}
