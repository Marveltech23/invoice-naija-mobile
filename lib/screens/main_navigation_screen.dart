import 'package:flutter/material.dart';
import '../core/constants.dart';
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
  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _screens = [
      DashboardScreen(
        onNavigateToTab: (index) {
          if (mounted) {
            setState(() => _currentIndex = index);
          }
        },
      ),
      const InvoicesScreen(),
      const QuotationsScreen(),
      const ExpensesScreen(),
      const ProfileScreen(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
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
          onDestinationSelected: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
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
