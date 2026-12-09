import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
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

  bool get _canViewCosts {
    if (_activeWorkspace != null) return _activeWorkspace!.canViewCostsAndProfit;
    final userId = SupabaseService.currentUser?.id ?? '';
    final cachedProfile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    if (cachedProfile?.isInvitedTeamMember == true) return false;
    return true;
  }

  bool get _canManageCustomers {
    if (_activeWorkspace != null) {
      return _activeWorkspace!.canManageCustomers || _activeWorkspace!.canManageAllCustomers;
    }
    final userId = SupabaseService.currentUser?.id ?? '';
    final cachedProfile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    if (cachedProfile?.isInvitedTeamMember == true) return false;
    return true;
  }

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
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    if (!_canManageCustomers) {
      _saveNewCustomerToCrm = false;
    }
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
      final cachedProfile = LocalCacheService.getCachedUserProfile(
        expectedUserId: SupabaseService.currentUser?.id ?? '',
      );
      if (cachedProfile != null) {
        final code = cachedProfile.currency.toUpperCase();
        if (AppConstants.currencySymbols.containsKey(code)) {
          _selectedCurrency = code;
        }
        if (cachedProfile.enableBankDetails) {
          _bankNameCtrl.text = cachedProfile.bankName ?? '';
          _accountNumberCtrl.text = cachedProfile.accountNumber ?? '';
          _accountNameCtrl.text = cachedProfile.accountName ?? '';
        }
      }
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
          final code = profile.currency.toUpperCase();
          if (widget.invoiceToEdit == null && AppConstants.currencySymbols.containsKey(code)) {
            _selectedCurrency = code;
          }
          if (profile.enableBankDetails) {
            if (_bankNameCtrl.text.isEmpty) _bankNameCtrl.text = profile.bankName ?? '';
            if (_accountNumberCtrl.text.isEmpty) _accountNumberCtrl.text = profile.accountNumber ?? '';
            if (_accountNameCtrl.text.isEmpty) _accountNameCtrl.text = profile.accountName ?? '';
          }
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
      backgroundColor: AppColors.surface,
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
                left: 20,
                right: 20,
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
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: AppColors.primaryTint,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.people_outline_rounded, color: AppColors.primary, size: 18),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Select Customer',
                                style: GoogleFonts.figtree(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    onChanged: (val) => setSheetState(() => query = val),
                    style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                    decoration: InputDecoration(
                      hintText: 'Search by name, phone, or company...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18, color: AppColors.muted),
                      filled: true,
                      fillColor: AppColors.background,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.person_off_rounded, size: 36, color: AppColors.mutedLight),
                                const SizedBox(height: 8),
                                Text(
                                  customers.isEmpty ? 'No customers saved yet.' : 'No customer matches "$query"',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.figtree(
                                    color: AppColors.muted,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (context, index) => const Divider(height: 1, color: AppColors.border),
                            itemBuilder: (ctx, i) {
                              final cust = filtered[i];
                              return ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                leading: CircleAvatar(
                                  backgroundColor: AppColors.primaryTint,
                                  child: Text(
                                    cust.name.isNotEmpty ? cust.name[0].toUpperCase() : '?',
                                    style: GoogleFonts.figtree(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primaryDeep,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  cust.name,
                                  style: GoogleFonts.figtree(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                    color: AppColors.ink,
                                  ),
                                ),
                                subtitle: Text(
                                  [cust.phone, cust.companyName].where((s) => s != null && s.isNotEmpty).join(' • '),
                                  style: GoogleFonts.figtree(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.muted,
                                  ),
                                ),
                                trailing: const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.mutedLight),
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

      // Auto-save customer to CRM if requested and permitted
      if (customerId == null && _saveNewCustomerToCrm && _canManageCustomers) {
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
              content: Text('Invoice ${updated.invoiceNumber} updated.'),
              backgroundColor: AppColors.primary,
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
            final upgraded = await PlanUpgradeDialog.show(
              context,
              title: 'Invoice Limit Reached',
              message: errStr,
            );
            if (upgraded == true && mounted) {
              await _loadProfileAndDefaults();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Plan activated! Tap save to create your invoice now.'),
                  backgroundColor: AppColors.primary,
                ),
              );
            }
          } else {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                title: Text(
                  'Invoice Notice',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                content: Text(
                  errStr,
                  style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text(
                      'OK',
                      style: GoogleFonts.figtree(color: AppColors.primaryDeep, fontWeight: FontWeight.w700),
                    ),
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: AppColors.ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.invoiceToEdit != null ? 'Edit ${widget.invoiceToEdit!.invoiceNumber}' : 'New Invoice',
          style: GoogleFonts.figtree(
            color: AppColors.ink,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            fontSize: 20,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppTheme.screenPadding),
        children: [
          // 1. Client Card with CRM Integration
          _buildCard(
            title: 'Customer Details',
            icon: Icons.person_outline_rounded,
            trailing: TextButton.icon(
              onPressed: _openCustomerPicker,
              icon: const Icon(Icons.contacts_rounded, size: 15, color: AppColors.primaryDeep),
              label: Text(
                'Pick from CRM',
                style: GoogleFonts.figtree(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryDeep,
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                backgroundColor: AppColors.primaryTint,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: AppColors.primaryTintBorder),
                ),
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
                _buildField(
                  'Customer Phone (for WhatsApp)',
                  _customerPhoneCtrl,
                  hint: 'e.g. 08012345678',
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 12),
                _buildField(
                  'Customer Address',
                  _customerAddressCtrl,
                  hint: 'e.g. Victoria Island, Lagos',
                ),
                if (_selectedCustomerId == null && _canManageCustomers) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      SizedBox(
                        height: 24,
                        width: 24,
                        child: Checkbox(
                          value: _saveNewCustomerToCrm,
                          activeColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.border, width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                          onChanged: (v) => setState(() => _saveNewCustomerToCrm = v ?? true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Save new customer to CRM directory',
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: AppTheme.cardGap),

          // 2. Invoice Currency Selector
          _buildCard(
            title: 'Invoice Currency',
            icon: Icons.currency_exchange_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Billing Currency',
                  style: GoogleFonts.figtree(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedCurrency,
                      isExpanded: true,
                      dropdownColor: AppColors.surface,
                      icon: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.ink),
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
                                  color: AppColors.primaryTint,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  curr['symbol']!,
                                  style: GoogleFonts.figtree(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: AppColors.primaryDeep,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  curr['name']!,
                                  style: GoogleFonts.figtree(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.ink,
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

          const SizedBox(height: AppTheme.cardGap),

          // 3. Line Items Card with Owner Profit Tracking
          _buildCard(
            title: 'Line Items & Pricing',
            icon: Icons.format_list_bulleted_rounded,
            child: Column(
              children: [
                ..._items.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final item = entry.value;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.primaryTint,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppColors.primaryTintBorder),
                              ),
                              child: Text(
                                '#${idx + 1}',
                                style: GoogleFonts.figtree(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: AppColors.primaryDeep,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                item.description.isEmpty ? 'New Item' : item.description,
                                style: GoogleFonts.figtree(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: AppColors.ink,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (_items.length > 1) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.danger),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () => _removeItem(idx),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          initialValue: item.description,
                          style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.ink),
                          decoration: _nestedInputDecoration(
                            label: 'Item Description',
                            hint: 'e.g. Web Design, Consultation, Goods Supply',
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
                                style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.ink),
                                decoration: _nestedInputDecoration(label: 'Qty'),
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
                                style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                                decoration: _nestedInputDecoration(
                                  label: 'Client Price ($_currencySymbol)',
                                  hint: '0.00',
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
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceMuted,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.lock_outline_rounded, size: 13, color: AppColors.muted),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        'Private Unit Cost ($_currencySymbol)',
                                        style: GoogleFonts.figtree(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.ink,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Hidden from client',
                                      style: GoogleFonts.figtree(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                TextFormField(
                                  key: ValueKey('inv_cost_${idx}_$_costsVersion'),
                                  initialValue: (item.costPrice != null && item.costPrice! > 0) ? '${item.costPrice}' : '',
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.ink),
                                  decoration: _nestedInputDecoration(
                                    hint: '0.00 (Optional — your cost per unit)',
                                    isDense: true,
                                  ),
                                  onChanged: (val) {
                                    final c = double.tryParse(val) ?? 0.0;
                                    setState(() => item.costPrice = c > 0 ? c : null);
                                  },
                                ),
                                if (item.unitPrice > 0 && item.costPrice != null && item.costPrice! > 0) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            'Item Cost: ${_fmt(item.totalCost)}',
                                            style: GoogleFonts.figtree(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.muted,
                                            ),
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
                                            style: GoogleFonts.figtree(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: item.profit >= 0 ? AppColors.primaryDeep : AppColors.danger,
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
                            style: GoogleFonts.figtree(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _addItem,
                    icon: const Icon(Icons.add_rounded, size: 18, color: AppColors.primaryDeep),
                    label: Text(
                      'Add Another Item',
                      style: GoogleFonts.figtree(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryDeep,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      side: const BorderSide(color: AppColors.primaryTintBorder),
                      backgroundColor: AppColors.primaryTint,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.buttonRadius)),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: AppTheme.cardGap),

          // 4. Nigerian VAT (7.5%)
          Container(
            padding: const EdgeInsets.all(AppTheme.cardPadding),
            decoration: AppTheme.flatCard(),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.account_balance_rounded, color: AppColors.primary, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nigerian Statutory VAT (7.5%)',
                        style: GoogleFonts.figtree(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Calculates FIRS 7.5% Value Added Tax',
                        style: GoogleFonts.figtree(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _vatEnabled,
                  activeThumbColor: AppColors.white,
                  activeTrackColor: AppColors.primary,
                  inactiveThumbColor: AppColors.muted,
                  inactiveTrackColor: AppColors.surfaceMuted,
                  onChanged: (val) => setState(() => _vatEnabled = val),
                ),
              ],
            ),
          ),

          const SizedBox(height: AppTheme.cardGap),

          // 5. Payment & Bank Account
          _buildCard(
            title: 'Bank Payment Details',
            icon: Icons.payment_rounded,
            child: Column(
              children: [
                _buildField('Bank Name', _bankNameCtrl, hint: 'e.g. Zenith Bank, GTBank, OPay'),
                const SizedBox(height: 12),
                _buildField('Account Number', _accountNumberCtrl, hint: 'e.g. 1023456789', keyboardType: TextInputType.number),
                const SizedBox(height: 12),
                _buildField('Account Name', _accountNameCtrl, hint: 'e.g. Marvab Technologies Limited'),
                const SizedBox(height: 12),
                _buildField('Additional Notes / Terms', _notesCtrl, hint: 'e.g. Payment due within 14 days'),
              ],
            ),
          ),

          const SizedBox(height: 160), // padding for bottom bar
        ],
      ),
      bottomSheet: Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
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
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.primaryTintBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.lock_outline_rounded, size: 14, color: AppColors.primaryDeep),
                      const SizedBox(width: 6),
                      Text(
                        'Private profit: ',
                        style: GoogleFonts.figtree(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${_fmt(_totalProfit)} (${_profitMargin.toStringAsFixed(1)}%)',
                            style: GoogleFonts.figtree(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDeep,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Hidden',
                        style: GoogleFonts.figtree(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: AppColors.muted,
                        ),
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
                            style: GoogleFonts.figtree(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                        if (_vatEnabled)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '+ VAT: ${_fmt(_vatAmount)}',
                              style: GoogleFonts.figtree(
                                fontSize: 12,
                                color: AppColors.primaryDeep,
                                fontWeight: FontWeight.w700,
                              ),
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
                        Text(
                          'CLIENT TOTAL DUE',
                          style: GoogleFonts.figtree(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                            color: AppColors.muted,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            _fmt(_totalAmount),
                            style: GoogleFonts.figtree(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: AppColors.ink,
                            ),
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
                height: AppTheme.buttonHeight,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _handleSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.5),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2),
                        )
                      : Text(
                          widget.invoiceToEdit != null ? 'Save Changes' : 'Generate & Save Invoice',
                          style: GoogleFonts.figtree(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.white,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _nestedInputDecoration({
    String? label,
    String? hint,
    bool isDense = false,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted),
      hintStyle: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.mutedLight),
      filled: true,
      fillColor: AppColors.surface,
      isDense: isDense,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: isDense ? 10 : 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  Widget _buildCard({required String title, required IconData icon, required Widget child, Widget? trailing}) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.figtree(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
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
          const SizedBox(height: 16),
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
        Text(
          label,
          style: GoogleFonts.figtree(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          keyboardType: keyboardType,
          onChanged: onChanged,
          style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.mutedLight),
            filled: true,
            fillColor: AppColors.background,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}
