import 'package:flutter/material.dart';
import '../core/constants.dart';
import '../services/workspace_service.dart';
import 'dashboard_screen.dart';
import 'invoices_screen.dart';
import 'quotations_screen.dart';
import 'expenses_screen.dart';
import 'profile_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;
  const MainNavigationScreen({super.key, this.initialIndex = 0});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late int _currentIndex;
  late final Set<int> _visitedTabs;
  late final List<Widget?> _screens;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _visitedTabs = {widget.initialIndex};
    _screens = List<Widget?>.filled(5, null);
    _screens[widget.initialIndex] = _buildTab(widget.initialIndex);
    // Automatically accept any pending team invite for this logged-in user on app launch
    WorkspaceService.autoAcceptPendingInvites().catchError((_) => false);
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
    setState(() {
      _currentIndex = index;
      if (_visitedTabs.add(index)) {
        _screens[index] = _buildTab(index);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: List<Widget>.generate(
          _screens.length,
          (i) => _screens[i] ?? const SizedBox.shrink(),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(
            top: BorderSide(
              color: AppConstants.slate200.withValues(alpha: 0.8),
              width: 1,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          backgroundColor: Colors.white,
          indicatorColor: AppConstants.primary.withValues(alpha: 0.12),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: _selectTab,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined, color: AppConstants.slate600),
              selectedIcon: Icon(Icons.dashboard, color: AppConstants.primary),
              label: 'Dashboard',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined, color: AppConstants.slate600),
              selectedIcon: Icon(Icons.receipt_long, color: AppConstants.primary),
              label: 'Invoices',
            ),
            NavigationDestination(
              icon: Icon(Icons.request_quote_outlined, color: AppConstants.slate600),
              selectedIcon: Icon(Icons.request_quote, color: AppConstants.primary),
              label: 'Quotes',
            ),
            NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined, color: AppConstants.slate600),
              selectedIcon: Icon(Icons.account_balance_wallet, color: AppConstants.primary),
              label: 'Expenses',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined, color: AppConstants.slate600),
              selectedIcon: Icon(Icons.settings, color: AppConstants.primary),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
