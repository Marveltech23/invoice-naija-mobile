import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/constants.dart';
import '../models/customer.dart';
import '../services/local_cache_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import 'customer_detail_screen.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  List<Customer> _customers = [];
  List<Customer> _filteredCustomers = [];
  bool _isLoading = true;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    final cachedProfile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _customers = cachedProfile != null ? LocalCacheService.getCachedCustomers() : [];
    _filteredCustomers = _customers;
    final hasData = _customers.isNotEmpty;
    _isLoading = !hasData;
    _loadData(silent: hasData);
    _searchCtrl.addListener(_onSearchChanged);
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
    _loadData(silent: false, forceRefresh: true);
  }

  @override
  void dispose() {
    WorkspaceService.workspaceVersion.removeListener(_onWorkspaceChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Customer> _applyFilter(List<Customer> source, String rawQuery) {
    final query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return source;
    return source.where((c) {
      final name = c.name.toLowerCase();
      final phone = c.phone?.toLowerCase() ?? '';
      final email = c.email?.toLowerCase() ?? '';
      final company = c.companyName?.toLowerCase() ?? '';
      return name.contains(query) ||
          phone.contains(query) ||
          email.contains(query) ||
          company.contains(query);
    }).toList();
  }

  void _onSearchChanged() {
    setState(() {
      _filteredCustomers = _applyFilter(_customers, _searchCtrl.text);
    });
  }

  Future<void> _loadData({bool silent = false, bool forceRefresh = false}) async {
    if (!silent) setState(() => _isLoading = true);
    final customers = await SupabaseService.getCustomers(forceRefresh: forceRefresh);
    if (mounted) {
      setState(() {
        _customers = customers;
        _filteredCustomers = _applyFilter(customers, _searchCtrl.text);
        _isLoading = false;
      });
    }
  }

  Future<void> _showAddCustomerDialog([Customer? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final companyCtrl = TextEditingController(text: existing?.companyName ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
          left: 20,
          right: 20,
          top: 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    existing == null ? 'Add New Customer' : 'Edit Customer',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppConstants.slate900,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildModalField('Full Name / Business Name *', nameCtrl, hint: 'e.g. Aliko Dangote'),
              const SizedBox(height: 10),
              _buildModalField('Company Name', companyCtrl, hint: 'e.g. Dangote Group'),
              const SizedBox(height: 10),
              _buildModalField('Phone Number', phoneCtrl, hint: 'e.g. 08012345678', keyboardType: TextInputType.phone),
              const SizedBox(height: 10),
              _buildModalField('Email Address', emailCtrl, hint: 'e.g. customer@example.com', keyboardType: TextInputType.emailAddress),
              const SizedBox(height: 10),
              _buildModalField('Address', addressCtrl, hint: 'e.g. Lagos, Nigeria'),
              const SizedBox(height: 10),
              _buildModalField('Notes', notesCtrl, hint: 'e.g. Preferred client'),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Customer name is required')),
                      );
                      return;
                    }

                    if (existing == null) {
                      await SupabaseService.createCustomer(
                        name: name,
                        companyName: companyCtrl.text.trim().isEmpty ? null : companyCtrl.text.trim(),
                        phone: phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
                        email: emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
                        address: addressCtrl.text.trim().isEmpty ? null : addressCtrl.text.trim(),
                        notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
                      );
                    } else {
                      final updated = Customer(
                        id: existing.id,
                        businessProfileId: existing.businessProfileId,
                        userId: existing.userId,
                        name: name,
                        companyName: companyCtrl.text.trim().isEmpty ? null : companyCtrl.text.trim(),
                        phone: phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
                        email: emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
                        address: addressCtrl.text.trim().isEmpty ? null : addressCtrl.text.trim(),
                        notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
                        createdAt: existing.createdAt,
                      );
                      await SupabaseService.updateCustomer(updated);
                    }

                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    existing == null ? 'Save Customer' : 'Update Customer',
                    style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );

    nameCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    companyCtrl.dispose();
    addressCtrl.dispose();
    notesCtrl.dispose();

    if (result == true) {
      _loadData(forceRefresh: true);
    }
  }

  Widget _buildModalField(String label, TextEditingController ctrl, {String? hint, TextInputType? keyboardType}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.slate700)),
        const SizedBox(height: 4),
        TextField(
          controller: ctrl,
          keyboardType: keyboardType,
          style: GoogleFonts.plusJakartaSans(fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.plusJakartaSans(color: AppConstants.slate500, fontSize: 13),
            isDense: true,
            filled: true,
            fillColor: AppConstants.slate50,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppConstants.slate200)),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        title: Text(
          'Customers & Clients',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: AppConstants.slate900,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppConstants.primary))
          : RefreshIndicator(
              onRefresh: () => _loadData(forceRefresh: true),
              color: AppConstants.primary,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Search Bar
                          TextField(
                            controller: _searchCtrl,
                            style: GoogleFonts.plusJakartaSans(fontSize: 14),
                            decoration: InputDecoration(
                              hintText: 'Search by customer name, phone, or company...',
                              hintStyle: GoogleFonts.plusJakartaSans(color: AppConstants.slate500, fontSize: 13),
                              prefixIcon: const Icon(Icons.search, color: AppConstants.slate500, size: 20),
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppConstants.slate200)),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppConstants.slate200)),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Client Directory',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.w800, color: AppConstants.slate900),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${_filteredCustomers.length} total',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ),
                  if (_filteredCustomers.isEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppConstants.slate200),
                          ),
                          child: Column(
                            children: [
                              Icon(Icons.people_outline, size: 48, color: AppConstants.slate500.withValues(alpha: 0.5)),
                              const SizedBox(height: 12),
                              Text(
                                _customers.isEmpty ? 'No customers added yet' : 'No matching customers',
                                style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: AppConstants.slate800),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _customers.isEmpty
                                    ? 'Add customer contacts to streamline invoicing and track customer balances.'
                                    : 'Try searching with a different name or phone number.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverList.builder(
                        itemCount: _filteredCustomers.length,
                        itemBuilder: (context, index) => _buildCustomerCard(_filteredCustomers[index]),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddCustomerDialog(),
        backgroundColor: AppConstants.primary,
        icon: const Icon(Icons.person_add, color: Colors.white),
        label: Text(
          'Add Customer',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildCustomerCard(Customer customer) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppConstants.slate200),
      ),
      color: Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final res = await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => CustomerDetailScreen(customer: customer)),
          );
          if (res == true) _loadData();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    backgroundColor: AppConstants.primaryLight,
                    radius: 20,
                    child: Text(
                      customer.name.isNotEmpty ? customer.name[0].toUpperCase() : 'C',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w900,
                        color: AppConstants.primaryDark,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          customer.name,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.slate900,
                          ),
                        ),
                        if (customer.companyName != null && customer.companyName!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            customer.companyName!,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: AppConstants.slate500,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (customer.phone != null && customer.phone!.isNotEmpty) ...[
                    IconButton(
                      icon: const Icon(Icons.phone, color: AppConstants.primary, size: 20),
                      onPressed: () {
                        final telUri = Uri.parse('tel:${customer.phone}');
                        launchUrl(telUri);
                      },
                    ),
                  ],
                ],
              ),
              if (customer.phone != null || customer.email != null) ...[
                const Divider(height: 20),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    if (customer.phone != null && customer.phone!.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.call_outlined, size: 14, color: AppConstants.slate500),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(customer.phone!, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate700), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                    if (customer.email != null && customer.email!.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.email_outlined, size: 14, color: AppConstants.slate500),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(customer.email!, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate700), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
