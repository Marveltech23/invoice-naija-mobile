import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/admin_message.dart';
import '../services/admin_messages_service.dart';
import '../services/app_refresh_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../widgets/admin_alert_banner_overlay.dart';
import 'dashboard_screen.dart';
import 'invoice_detail_screen.dart';
import 'invoices_screen.dart';
import 'messages_screen.dart';
import 'pricing_screen.dart';
import 'quotation_detail_screen.dart';
import 'quotations_screen.dart';
import 'expenses_screen.dart';
import 'profile_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;
  const MainNavigationScreen({super.key, this.initialIndex = 0});

  /// Cross-screen tab switch request notifier used by modal/pushed screens
  /// (such as TeamWorkspaceScreen's Owner Oversight jump-to-records sheet).
  static final ValueNotifier<int?> requestedTabIndex = ValueNotifier<int?>(null);
  static int _activeCount = 0;
  static bool get isActive => _activeCount > 0;

  static void requestTab(int tabIndex) {
    requestedTabIndex.value = null;
    requestedTabIndex.value = tabIndex;
  }

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with WidgetsBindingObserver {
  static const Duration _adminAlertSyncCooldown = Duration(seconds: 15);

  late int _currentIndex;
  late final Set<int> _visitedTabs;
  late final List<Widget?> _screens;
  DateTime? _lastAdminAlertSyncAt;

  @override
  void initState() {
    super.initState();
    MainNavigationScreen._activeCount++;
    WidgetsBinding.instance.addObserver(this);
    InvoiceNotificationService.tappedPayload.addListener(_onAdminNotificationTapped);
    MainNavigationScreen.requestedTabIndex.addListener(_onTabRequested);

    _currentIndex = widget.initialIndex;
    _visitedTabs = {widget.initialIndex};
    _screens = List<Widget?>.filled(5, null);
    _screens[widget.initialIndex] = _buildTab(widget.initialIndex);

    // Hydrate unread admin alert badge immediately from local cache
    final cachedMessages = LocalCacheService.getCachedAdminMessages();
    AdminMessagesService.unreadCountNotifier.value =
        cachedMessages.where((m) => !m.isRead).length;

    // Automatically accept any pending team invite for this logged-in user on app launch
    WorkspaceService.autoAcceptPendingInvites().catchError((_) => false);

    // Check for new admin alert notifications right on app launch
    _syncAdminAlerts(forceRefresh: true);

    // Handle cold-start tap on an admin alert notification
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onAdminNotificationTapped();
    });
  }

  void _onTabRequested() {
    final target = MainNavigationScreen.requestedTabIndex.value;
    if (target == null || !mounted) return;
    MainNavigationScreen.requestedTabIndex.value = null;
    if (target >= 0 && target < _screens.length) {
      _selectTab(target);
    }
  }

  @override
  void dispose() {
    MainNavigationScreen._activeCount =
        (MainNavigationScreen._activeCount - 1).clamp(0, 9999);
    WidgetsBinding.instance.removeObserver(this);
    InvoiceNotificationService.tappedPayload.removeListener(_onAdminNotificationTapped);
    MainNavigationScreen.requestedTabIndex.removeListener(_onTabRequested);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      AppRefreshService.triggerForegroundResume();
      final elapsed = _lastAdminAlertSyncAt == null
          ? _adminAlertSyncCooldown
          : DateTime.now().difference(_lastAdminAlertSyncAt!);
      if (elapsed >= _adminAlertSyncCooldown) {
        _syncAdminAlerts(forceRefresh: true);
      }
    }
  }

  Future<void> _syncAdminAlerts({bool forceRefresh = false}) async {
    final userId = SupabaseService.currentUser?.id ?? '';
    if (userId.isEmpty) return;
    _lastAdminAlertSyncAt = DateTime.now();
    try {
      final profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);
      await AdminMessagesService.syncAndNotifyNewMessages(
        profile: profile,
        forceRefresh: forceRefresh,
      );
    } catch (_) {}
  }

  Future<void> _onAdminNotificationTapped() async {
    final payload = InvoiceNotificationService.tappedPayload.value;
    if (payload == null || payload.isEmpty) return;

    final userId = SupabaseService.currentUser?.id ?? '';
    final profile = LocalCacheService.getCachedUserProfile(expectedUserId: userId);

    // 1. Admin broadcast / direct alert -> MessagesScreen
    final adminMsgId = InvoiceNotificationService.parseAdminMessagePayload(payload);
    if (adminMsgId != null ||
        payload == InvoiceNotificationService.adminMessagesInboxPayload) {
      InvoiceNotificationService.tappedPayload.value = null;
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MessagesScreen(
            initialMessageId: adminMsgId,
            profile: profile,
          ),
        ),
      );
      return;
    }

    // 2. Due / overdue specific invoice -> InvoiceDetailScreen
    final invoiceId = InvoiceNotificationService.parseInvoicePayload(payload);
    if (invoiceId != null) {
      InvoiceNotificationService.tappedPayload.value = null;
      if (!mounted) return;
      var invoices = LocalCacheService.getCachedInvoices();
      var match = invoices.where((i) => i.id == invoiceId).firstOrNull;
      if (match == null) {
        try {
          invoices = await SupabaseService.getInvoices();
          match = invoices.where((i) => i.id == invoiceId).firstOrNull;
        } catch (_) {}
      }
      if (!mounted) return;
      if (match != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => InvoiceDetailScreen(invoice: match!, profile: profile),
          ),
        );
      } else {
        _selectTab(1);
      }
      return;
    }

    // 3. Expiring quotation -> QuotationDetailScreen
    final quoteId = InvoiceNotificationService.parseQuotationPayload(payload);
    if (quoteId != null) {
      InvoiceNotificationService.tappedPayload.value = null;
      if (!mounted) return;
      var quotes = LocalCacheService.getCachedQuotations();
      var match = quotes.where((q) => q.id == quoteId).firstOrNull;
      if (match == null) {
        try {
          quotes = await SupabaseService.getQuotations();
          match = quotes.where((q) => q.id == quoteId).firstOrNull;
        } catch (_) {}
      }
      if (!mounted) return;
      if (match != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => QuotationDetailScreen(quotation: match!),
          ),
        );
      } else {
        _selectTab(2);
      }
      return;
    }

    // 4. Subscription renewal countdown -> Settings & Profile tab (+ Pricing in direct Paystack builds)
    if (InvoiceNotificationService.isSubscriptionPayload(payload)) {
      InvoiceNotificationService.tappedPayload.value = null;
      if (!mounted) return;
      _selectTab(4);
      if (AppConstants.allowsDirectPaystack &&
          (profile == null || !profile.isInvitedTeamMember)) {
        Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => PricingScreen(initialProfile: profile),
          ),
        );
      }
      return;
    }

    // 5. Month-end business summary -> Expenses & Profit tab
    if (InvoiceNotificationService.isMonthlySummaryPayload(payload)) {
      InvoiceNotificationService.tappedPayload.value = null;
      if (!mounted) return;
      _selectTab(3);
      return;
    }

    // 6. Weekly briefing / multi-invoice due check -> switch to Dashboard so DashboardScreen opens Pending Checks
    if (_currentIndex != 0 && mounted) {
      _selectTab(0);
    }
  }

  Future<void> _openAlertMessage(AdminMessage msg) async {
    AdminMessagesService.dismissAlertBanner();
    if (!mounted) return;
    await showAdminMessageReaderSheet(context, msg);
  }

  Widget _buildTab(int index) {
    switch (index) {
      case 0:
        return DashboardScreen(
          onNavigateToTab: (targetIndex) {
            if (mounted) _selectTab(targetIndex);
          },
        );
      case 1:
        return const InvoicesScreen();
      case 2:
        return const QuotationsScreen();
      case 3:
        return const ExpensesScreen();
      case 4:
      default:
        return const ProfileScreen();
    }
  }

  void _selectTab(int index) {
    if (index < 0 || index >= _screens.length) return;
    if (index == _currentIndex) {
      HapticFeedback.selectionClick();
      AppRefreshService.triggerTabRefresh(index, reselected: true);
      return;
    }
    final isFirstVisit = !_visitedTabs.contains(index);
    setState(() {
      _currentIndex = index;
      if (_visitedTabs.add(index)) {
        _screens[index] = _buildTab(index);
      }
    });
    if (!isFirstVisit) {
      AppRefreshService.triggerTabRefresh(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          IndexedStack(
            index: _currentIndex,
            children: List<Widget>.generate(
              _screens.length,
              (i) => _screens[i] ?? const SizedBox.shrink(),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<AdminMessage?>(
              valueListenable: AdminMessagesService.latestAlertBanner,
              builder: (context, alertMsg, _) {
                return AdminAlertBannerOverlay(
                  message: alertMsg,
                  onTapRead: _openAlertMessage,
                  onDismiss: AdminMessagesService.dismissAlertBanner,
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(
              color: AppColors.border,
              width: 1,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          backgroundColor: AppColors.surface,
          indicatorColor: AppColors.primaryTint,
          surfaceTintColor: AppColors.transparent,
          elevation: 0,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: _selectTab,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.grid_view_rounded, color: AppColors.muted),
              selectedIcon: Icon(Icons.grid_view_rounded, color: AppColors.primary),
              label: 'Dashboard',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_rounded, color: AppColors.muted),
              selectedIcon: Icon(Icons.receipt_long_rounded, color: AppColors.primary),
              label: 'Invoices',
            ),
            NavigationDestination(
              icon: Icon(Icons.request_quote_rounded, color: AppColors.muted),
              selectedIcon: Icon(Icons.request_quote_rounded, color: AppColors.primary),
              label: 'Quotes',
            ),
            NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_rounded, color: AppColors.muted),
              selectedIcon: Icon(Icons.account_balance_wallet_rounded, color: AppColors.primary),
              label: 'Expenses',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_rounded, color: AppColors.muted),
              selectedIcon: Icon(Icons.settings_rounded, color: AppColors.primary),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
