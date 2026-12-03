import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/theme.dart';
import '../models/customer.dart';
import '../models/user_profile.dart';
import '../models/workspace_team.dart';
import '../services/local_cache_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../services/app_refresh_service.dart';
import '../widgets/network_error_dialog.dart';
import 'customer_detail_screen.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  UserProfile? _profile;
  WorkspaceSummary? _activeWorkspace;
  List<Customer> _customers = [];
  List<Customer> _filteredCustomers = [];
  bool _isLoading = true;
  final _searchCtrl = TextEditingController();

  bool get _canManageCustomers {
    if (_activeWorkspace != null) {
      return _activeWorkspace!.canManageCustomers || _activeWorkspace!.canManageAllCustomers;
    }
    return _profile?.isInvitedTeamMember != true;
  }

  @override
  void initState() {
    super.initState();
    WorkspaceService.workspaceVersion.addListener(_onWorkspaceChanged);
    AppRefreshService.tabRefreshTick.addListener(_onForegroundRefresh);
    AppRefreshService.dataVersion.addListener(_onDataVersionChanged);
    final userId = SupabaseService.currentUser?.id ?? '';
    _profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _customers = _profile != null ? LocalCacheService.getCachedCustomers() : [];
    _filteredCustomers = _customers;
    final hasData = _customers.isNotEmpty;
    _isLoading = !hasData;
    _loadData(silent: hasData);
    _searchCtrl.addListener(_onSearchChanged);
  }

  void _onForegroundRefresh() {
    if (!mounted || AppRefreshService.lastTargetTabIndex != -1) return;
    _loadData(silent: true, forceRefresh: true);
  }

  void _onDataVersionChanged() {
    if (!mounted) return;
    _loadData(silent: true);
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
    _activeWorkspace = WorkspaceService.getCachedActiveWorkspace();
    _loadData(silent: false, forceRefresh: true);
  }

  @override
  void dispose() {
    WorkspaceService.workspaceVersion.removeListener(_onWorkspaceChanged);
    AppRefreshService.tabRefreshTick.removeListener(_onForegroundRefresh);
    AppRefreshService.dataVersion.removeListener(_onDataVersionChanged);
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
    final results = await Future.wait<dynamic>([
      SupabaseService.getCustomers(forceRefresh: forceRefresh),
      WorkspaceService.getActiveWorkspace(forceRefresh: forceRefresh).catchError((_) => _activeWorkspace),
      SupabaseService.getUserProfile(forceRefresh: forceRefresh),
    ]);
    final customers = results[0] as List<Customer>;
    final ws = results[1] as WorkspaceSummary?;
    final profile = results[2] as UserProfile?;
    if (mounted) {
      setState(() {
        _customers = customers;
        _filteredCustomers = _applyFilter(customers, _searchCtrl.text);
        _activeWorkspace = ws;
        _profile = profile;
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
      backgroundColor: AppColors.surface,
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
                    existing == null ? 'Add client' : 'Edit client',
                    style: GoogleFonts.figtree(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildModalField('Full name / Business name *', nameCtrl, hint: 'e.g. Chinedu Okafor'),
              const SizedBox(height: 12),
              _buildModalField('Company name', companyCtrl, hint: 'e.g. Okafor Trading Ltd'),
              const SizedBox(height: 12),
              _buildModalField('Phone number', phoneCtrl, hint: 'e.g. 08012345678', keyboardType: TextInputType.phone),
              const SizedBox(height: 12),
              _buildModalField('Email address', emailCtrl, hint: 'e.g. client@example.com', keyboardType: TextInputType.emailAddress),
              const SizedBox(height: 12),
              _buildModalField('Address', addressCtrl, hint: 'e.g. Lagos, Nigeria'),
              const SizedBox(height: 12),
              _buildModalField('Notes', notesCtrl, hint: 'Optional notes'),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Client name is required')),
                      );
                      return;
                    }

                    try {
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
                          createdBy: existing.createdBy,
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
                    } catch (e, st) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(NetworkErrorHelper.getFriendlyMessage(
                              e,
                              stackTrace: st,
                              context: 'save_customer',
                              fallbackMessage: 'Unable to save client right now.',
                            )),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                    existing == null ? 'Save client' : 'Update client',
                    style: GoogleFonts.figtree(color: AppColors.white, fontSize: 15, fontWeight: FontWeight.w700),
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
        Text(label, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink)),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          keyboardType: keyboardType,
          style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.figtree(color: AppColors.mutedLight, fontSize: 14),
            isDense: true,
            filled: true,
            fillColor: AppColors.background,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          'Clients',
          style: GoogleFonts.figtree(
            fontWeight: FontWeight.w800,
            fontSize: 22,
            letterSpacing: -0.4,
            color: AppColors.ink,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : RefreshIndicator(
              onRefresh: () => _loadData(forceRefresh: true),
              color: AppColors.primary,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _searchCtrl,
                            style: GoogleFonts.figtree(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.ink),
                            decoration: InputDecoration(
                              hintText: 'Search by name, phone, or company...',
                              hintStyle: GoogleFonts.figtree(color: AppColors.mutedLight, fontSize: 14),
                              prefixIcon: const Icon(Icons.search_rounded, color: AppColors.muted, size: 20),
                              isDense: true,
                              filled: true,
                              fillColor: AppColors.surface,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Client directory',
                                  style: GoogleFonts.figtree(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${_filteredCustomers.length} total',
                                style: GoogleFonts.figtree(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted),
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
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                          decoration: AppTheme.flatCard(),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryTint,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(Icons.people_rounded, size: 32, color: AppColors.primary),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _customers.isEmpty ? 'No clients yet' : 'No matching clients',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.figtree(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _customers.isEmpty
                                    ? 'Add your first client to save their details for invoicing.'
                                    : 'Try searching with a different name or phone number.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverList.builder(
                        itemCount: _filteredCustomers.length,
                        itemBuilder: (context, index) => _buildCustomerCard(_filteredCustomers[index]),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            ),
      floatingActionButton: _canManageCustomers
          ? FloatingActionButton.extended(
              onPressed: () => _showAddCustomerDialog(),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              icon: const Icon(Icons.person_add_rounded, color: AppColors.white),
              label: Text(
                'Add Client',
                style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.white),
              ),
            )
          : null,
    );
  }

  Widget _buildCustomerCard(Customer customer) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: AppTheme.flatCard(),
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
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
                      backgroundColor: AppColors.primaryTint,
                      radius: 20,
                      child: Text(
                        customer.name.isNotEmpty ? customer.name[0].toUpperCase() : 'C',
                        style: GoogleFonts.figtree(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDeep,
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
                            style: GoogleFonts.figtree(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          if (customer.companyName != null && customer.companyName!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              customer.companyName!,
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                color: AppColors.muted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (customer.phone != null && customer.phone!.isNotEmpty) ...[
                      IconButton(
                        icon: const Icon(Icons.phone_rounded, color: AppColors.primary, size: 20),
                        onPressed: () {
                          final telUri = Uri.parse('tel:${customer.phone}');
                          launchUrl(telUri);
                        },
                      ),
                    ],
                  ],
                ),
                if (customer.phone != null || customer.email != null) ...[
                  const Divider(height: 20, color: AppColors.border),
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      if (customer.phone != null && customer.phone!.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.call_rounded, size: 14, color: AppColors.muted),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(customer.phone!, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSoft), maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                      if (customer.email != null && customer.email!.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.email_rounded, size: 14, color: AppColors.muted),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(customer.email!, style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSoft), maxLines: 1, overflow: TextOverflow.ellipsis),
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
      ),
    );
  }
}
