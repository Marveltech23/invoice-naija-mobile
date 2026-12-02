import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../widgets/network_error_dialog.dart';
import '../widgets/plan_upgrade_dialog.dart';
import 'invoice_detail_screen.dart';

class CreateInvoiceScreen extends StatefulWidget {
  final Customer? preselectedCustomer;
  final Invoice? invoiceToEdit;

  const CreateInvoiceScreen({
    super.key,
    this.preselectedCustomer,
    this.invoiceToEdit,
  });

  @override
  State<CreateInvoiceScreen> createState() => _CreateInvoiceScreenState();
}

class _CreateInvoiceScreenState extends State<CreateInvoiceScreen> {
  final _customerNameCtrl = TextEditingController();
  final _customerPhoneCtrl = TextEditingController();
  final _customerAddressCtrl = TextEditingController();
  String? _selectedCustomerId;
  bool _saveNewCustomerToCrm = true;

  final _bankNameCtrl = TextEditingController();
  final _accountNumberCtrl = TextEditingController();
  final _accountNameCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  final List<InvoiceItem> _items = [
    InvoiceItem(description: '', quantity: 1, unitPrice: 0.0, costPrice: 0.0),
  ];

  bool _vatEnabled = false;
  String _selectedCurrency = 'NGN';
  DateTime _dueDate = DateTime.now().add(const Duration(days: 14));
  bool _isSaving = false;
  WorkspaceSummary? _activeWorkspace;
  int _costsVersion = 0;

  bool get _canViewCosts =>
      _activeWorkspace == null || _activeWorkspace!.canViewCostsAndProfit;

  String get _currencySymbol => AppConstants.getCurrencySymbol(_selectedCurrency);
  String _fmt(num amount) => AppConstants.formatCurrency(amount, currency: _selectedCurrency);

  double get _subTotal => _items.fold(0.0, (acc, item) => acc + item.total);
  double get _vatAmount => _vatEnabled ? (_subTotal * 0.075) : 0.0;
  double get _totalAmount => _subTotal + _vatAmount;
  double get _totalCost => _items.fold(0.0, (acc, item) => acc + item.totalCost);
  double get _totalProfit => _subTotal - _totalCost;
  double get _profitMargin => _subTotal > 0 ? (_totalProfit / _subTotal) * 100 : 0.0;

  @override
  void initState() {
    super.initState();
    if (widget.invoiceToEdit != null) {
      final inv = widget.invoiceToEdit!;
      _customerNameCtrl.text = inv.customerName;
      _customerPhoneCtrl.text = inv.customerPhone ?? '';
      _customerAddressCtrl.text = inv.customerAddress ?? '';
      _selectedCustomerId = inv.customerId;
      _bankNameCtrl.text = inv.bankName ?? '';
      _accountNumberCtrl.text = inv.accountNumber ?? '';
      _accountNameCtrl.text = inv.accountName ?? '';
      _notesCtrl.text = inv.notes ?? '';
      _vatEnabled = inv.vatEnabled;
      _selectedCurrency = inv.currency;
      _dueDate = inv.dueDate ?? DateTime.now().add(const Duration(days: 14));
      _items.clear();
      _items.addAll(inv.items.map((i) => InvoiceItem(
        id: i.id,
        description: i.description,
        quantity: i.quantity,
        unitPrice: i.unitPrice,
        costPrice: i.costPrice,
      )));
      _loadWorkspaceAndHydrateEditCosts(inv);
    } else {
      _loadProfileAndDefaults();
      if (widget.preselectedCustomer != null) {
        _applyCustomer(widget.preselectedCustomer!);
      }
    }
  }

  Future<void> _loadWorkspaceAndHydrateEditCosts(Invoice inv) async {
    final results = await Future.wait<dynamic>([
      WorkspaceService.getActiveWorkspace().catchError((_) => null),
      SupabaseService.hydrateSingleInvoiceCosts(inv).catchError((_) => inv),
    ]);
    if (!mounted) return;
    final ws = results[0] as WorkspaceSummary?;
    final hydrated = results[1] as Invoice;
    setState(() {
      _activeWorkspace = ws;
      if (ws == null || ws.canViewCostsAndProfit) {
        bool updatedAny = false;
        for (int i = 0; i < _items.length && i < hydrated.items.length; i++) {
          final hydratedCost = hydrated.items[i].costPrice;
          if ((_items[i].costPrice ?? 0) <= 0 && hydratedCost != null && hydratedCost > 0) {
            _items[i].costPrice = hydratedCost;
            updatedAny = true;
          }
        }
        if (updatedAny) _costsVersion++;
      }
    });
  }

  Future<void> _loadProfileAndDefaults() async {
    final results = await Future.wait<dynamic>([
      SupabaseService.getUserProfile(),
      WorkspaceService.getActiveWorkspace().catchError((_) => null),
    ]);
    final profile = results[0];
    final ws = results[1] as WorkspaceSummary?;
    if (mounted) {
      setState(() {
        _activeWorkspace = ws;
        if (profile != null) {
          if (_bankNameCtrl.text.isEmpty) _bankNameCtrl.text = profile.bankName ?? '';
          if (_accountNumberCtrl.text.isEmpty) _accountNumberCtrl.text = profile.accountNumber ?? '';
          if (_accountNameCtrl.text.isEmpty) _accountNameCtrl.text = profile.accountName ?? '';
        }
      });
    }
  }

  void _applyCustomer(Customer customer) {
    setState(() {
      _selectedCustomerId = customer.id;
      _customerNameCtrl.text = customer.name;
      _customerPhoneCtrl.text = customer.phone ?? '';
      _customerAddressCtrl.text = customer.address ?? '';
      _saveNewCustomerToCrm = false;
    });
  }

  void _addItem() {
    setState(() {
      _items.add(InvoiceItem(description: '', quantity: 1, unitPrice: 0.0, costPrice: 0.0));
    });
  }

  void _removeItem(int index) {
    if (_items.length > 1) {
      setState(() => _items.removeAt(index));
    }
  }

  Future<void> _openCustomerPicker() async {
    final customers = await SupabaseService.getCustomers();
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = query.trim().isEmpty
                ? customers
                : customers.where((c) =>
                    c.name.toLowerCase().contains(query.toLowerCase()) ||
                    (c.phone != null && c.phone!.contains(query)) ||
                    (c.companyName != null && c.companyName!.toLowerCase().contains(query.toLowerCase()))).toList();

            return Container(
              padding: EdgeInsets.only(
                top: 20,
                left: 16,
                right: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            const Icon(Icons.people, color: AppConstants.primary, size: 22),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Select Customer from CRM',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppConstants.slate900,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: AppConstants.slate500),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    onChanged: (val) => setSheetState(() => query = val),
                    style: GoogleFonts.plusJakartaSans(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Search customer name, phone, or company...',
                      prefixIcon: const Icon(Icons.search, size: 18, color: AppConstants.slate400),
                      filled: true,
                      fillColor: AppConstants.slate50,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppConstants.slate200)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.person_off_outlined, size: 40, color: AppConstants.slate400),
                                const SizedBox(height: 8),
                                Text(
                                  customers.isEmpty ? 'No customers in CRM yet.' : 'No customer matches "$query"',
                                  style: GoogleFonts.plusJakartaSans(color: AppConstants.slate500, fontSize: 13),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (context, index) => const Divider(height: 1, color: AppConstants.slate100),
                            itemBuilder: (ctx, i) {
                              final cust = filtered[i];
                              return ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                leading: CircleAvatar(
                                  backgroundColor: AppConstants.primaryLight,
                                  child: Text(
                                    cust.name.isNotEmpty ? cust.name[0].toUpperCase() : '?',
                                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: AppConstants.primary),
                                  ),
                                ),
                                title: Text(cust.name, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 14)),
                                subtitle: Text(
                                  [cust.phone, cust.companyName].where((s) => s != null && s.isNotEmpty).join(' • '),
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                                ),
                                trailing: const Icon(Icons.chevron_right, size: 18, color: AppConstants.slate400),
                                onTap: () {
                                  _applyCustomer(cust);
                                  Navigator.pop(ctx);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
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
      String? customerId = _selectedCustomerId;

      // Auto-save customer to CRM if requested and new
      if (customerId == null && _saveNewCustomerToCrm) {
        try {
          final newCust = await SupabaseService.createCustomer(
            name: customer,
            phone: _customerPhoneCtrl.text.trim().isEmpty ? null : _customerPhoneCtrl.text.trim(),
            address: _customerAddressCtrl.text.trim().isEmpty ? null : _customerAddressCtrl.text.trim(),
          );
          customerId = newCust.id;
        } catch (_) {}
      }

      if (widget.invoiceToEdit != null) {
        final updated = await SupabaseService.updateInvoice(
          invoiceId: widget.invoiceToEdit!.id,
          customerName: customer,
          customerId: customerId,
          customerPhone: _customerPhoneCtrl.text.trim().isEmpty ? null : _customerPhoneCtrl.text.trim(),
          customerAddress: _customerAddressCtrl.text.trim().isEmpty ? null : _customerAddressCtrl.text.trim(),
          items: validItems,
          vatEnabled: _vatEnabled,
          currency: _selectedCurrency,
          dueDate: _dueDate,
          notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
        );

        final userId = SupabaseService.currentUser?.id ?? '';
        if (userId.isNotEmpty) {
          InvoiceNotificationService.syncInvoiceNotifications(
            invoices: LocalCacheService.getCachedInvoices(),
            userId: userId,
          );
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ Invoice ${updated.invoiceNumber} updated successfully!'),
              backgroundColor: AppConstants.primary,
            ),
          );
          Navigator.of(context).pop(updated);
        }
      } else {
        final newInvoice = await SupabaseService.createInvoice(
          customerName: customer,
          customerId: customerId,
          customerPhone: _customerPhoneCtrl.text.trim().isEmpty ? null : _customerPhoneCtrl.text.trim(),
          customerAddress: _customerAddressCtrl.text.trim().isEmpty ? null : _customerAddressCtrl.text.trim(),
          items: validItems,
          vatEnabled: _vatEnabled,
          currency: _selectedCurrency,
          dueDate: _dueDate,
          bankName: _bankNameCtrl.text.trim().isEmpty ? null : _bankNameCtrl.text.trim(),
          accountNumber: _accountNumberCtrl.text.trim().isEmpty ? null : _accountNumberCtrl.text.trim(),
          accountName: _accountNameCtrl.text.trim().isEmpty ? null : _accountNameCtrl.text.trim(),
          notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
        );

        final userId = SupabaseService.currentUser?.id ?? '';
        if (userId.isNotEmpty) {
          InvoiceNotificationService.syncInvoiceNotifications(
            invoices: LocalCacheService.getCachedInvoices(),
            userId: userId,
          );
        }

        if (mounted) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => InvoiceDetailScreen(invoice: newInvoice)),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _handleSave);
        } else {
          final errStr = NetworkErrorHelper.getFriendlyMessage(e);
          if (errStr.contains('3 free starter') ||
              errStr.contains('out of invoice units') ||
              errStr.contains('Upgrade to Pro')) {
            PlanUpgradeDialog.show(
              context,
              title: 'Invoice Limit Reached',
              message: errStr,
            );
          } else {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                title: Text('Invoice Notice', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold)),
                content: Text(errStr),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('OK', style: TextStyle(color: AppConstants.primary, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            );
          }
        }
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
          widget.invoiceToEdit != null ? 'Edit ${widget.invoiceToEdit!.invoiceNumber}' : 'New Invoice',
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
          // 1. Client Card with CRM Integration
          _buildCard(
            title: 'Customer Details',
            icon: Icons.person_outline,
            trailing: TextButton.icon(
              onPressed: _openCustomerPicker,
              icon: const Icon(Icons.contacts, size: 16, color: AppConstants.primary),
              label: Text(
                'Pick from CRM',
                style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.primary),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                backgroundColor: AppConstants.primaryLight.withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildField(
                  'Customer / Company Name *',
                  _customerNameCtrl,
                  hint: 'e.g. Dangote Cement, Marveltech',
                  onChanged: (val) {
                    if (_selectedCustomerId != null) {
                      setState(() => _selectedCustomerId = null);
                    }
                  },
                ),
                const SizedBox(height: 12),
                _buildField('Customer Phone (for WhatsApp)', _customerPhoneCtrl, hint: 'e.g. 08012345678', keyboardType: TextInputType.phone),
                const SizedBox(height: 12),
                _buildField('Customer Address', _customerAddressCtrl, hint: 'e.g. Victoria Island, Lagos'),
                if (_selectedCustomerId == null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      SizedBox(
                        height: 24,
                        width: 24,
                        child: Checkbox(
                          value: _saveNewCustomerToCrm,
                          activeColor: AppConstants.primary,
                          onChanged: (v) => setState(() => _saveNewCustomerToCrm = v ?? true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Save new customer to CRM directory',
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate600),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 2. Invoice Currency Selector
          _buildCard(
            title: 'Invoice Currency',
            icon: Icons.currency_exchange,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Select Billing Currency',
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppConstants.slate700),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppConstants.slate300),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedCurrency,
                      isExpanded: true,
                      icon: const Icon(Icons.arrow_drop_down, color: AppConstants.primary),
                      items: AppConstants.supportedCurrencies.map((curr) {
                        return DropdownMenuItem<String>(
                          value: curr['code'],
                          child: Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppConstants.primaryLight,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  curr['symbol']!,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: AppConstants.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  curr['name']!,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppConstants.slate800,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _selectedCurrency = val;
                            if (_selectedCurrency != 'NGN' && _vatEnabled) {
                              _vatEnabled = false;
                            }
                          });
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 3. Line Items Card with Owner Profit Tracking
          _buildCard(
            title: 'Line Items & Pricing',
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
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppConstants.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '#${idx + 1}',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.white),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              item.description.isEmpty ? 'New Item' : item.description,
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppConstants.slate800),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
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
                            labelText: 'Item Description',
                            hintText: 'e.g. Web Design, Consultation, Goods Supply',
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
                                style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w600),
                                decoration: InputDecoration(
                                  labelText: 'Client Price ($_currencySymbol)',
                                  hintText: '0.00',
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
                        const SizedBox(height: 8),

                        // Private Unit Cost (Privileged Roles Only — Synced with Web `invoice_item_costs`)
                        if (_canViewCosts)
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFCBD5E1)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.lock, size: 12, color: AppConstants.slate600),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        'Private Unit Cost ($_currencySymbol)',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.slate700),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Hidden from client',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate500, fontStyle: FontStyle.italic),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                TextFormField(
                                  key: ValueKey('inv_cost_${idx}_$_costsVersion'),
                                  initialValue: (item.costPrice != null && item.costPrice! > 0) ? '${item.costPrice}' : '',
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  style: GoogleFonts.plusJakartaSans(fontSize: 13),
                                  decoration: InputDecoration(
                                    hintText: '0.00 (Optional — your cost/buy price per unit)',
                                    filled: true,
                                    fillColor: Colors.white,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppConstants.slate200)),
                                  ),
                                  onChanged: (val) {
                                    final c = double.tryParse(val) ?? 0.0;
                                    setState(() => item.costPrice = c > 0 ? c : null);
                                  },
                                ),
                                if (item.unitPrice > 0 && item.costPrice != null && item.costPrice! > 0) ...[
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            'Item Cost: ${_fmt(item.totalCost)}',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate600),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            'Est. Profit: ${_fmt(item.profit)} (${item.profitMarginPercent.toStringAsFixed(1)}%)',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: item.profit >= 0 ? AppConstants.primaryDark : Colors.red,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),

                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            'Client Total: ${_fmt(item.total)}',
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

          const SizedBox(height: 140), // padding for bottom bar
        ],
      ),
      bottomSheet: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, -4)),
          ],
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Private Profit Margin Summary
              if (_canViewCosts && _totalCost > 0)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.lock, size: 14, color: AppConstants.primary),
                      const SizedBox(width: 6),
                      Text(
                        'Your Private Profit: ',
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate700),
                      ),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${_fmt(_totalProfit)} (${_profitMargin.toStringAsFixed(1)}%)',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppConstants.primaryDark,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '(Hidden from Client)',
                        style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppConstants.slate500, fontStyle: FontStyle.italic),
                      ),
                    ],
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Subtotal: ${_fmt(_subTotal)}',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                          ),
                        ),
                        if (_vatEnabled)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '+ VAT: ${_fmt(_vatAmount)}',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.primaryDark, fontWeight: FontWeight.bold),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('CLIENT TOTAL DUE',
                            style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppConstants.slate500)),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            _fmt(_totalAmount),
                            style: GoogleFonts.plusJakartaSans(fontSize: 18, fontWeight: FontWeight.w900, color: AppConstants.slate900),
                          ),
                        ),
                      ],
                    ),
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
                      : Text(widget.invoiceToEdit != null ? 'Save Changes' : 'Generate & Save Invoice',
                          style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCard({required String title, required IconData icon, required Widget child, Widget? trailing}) {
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
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.bold, color: AppConstants.slate900),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                Flexible(child: trailing),
              ],
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _buildField(
    String label,
    TextEditingController ctrl, {
    String? hint,
    TextInputType? keyboardType,
    void Function(String)? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w700, color: AppConstants.slate700)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          keyboardType: keyboardType,
          onChanged: onChanged,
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
