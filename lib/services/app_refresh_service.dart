import 'package:flutter/foundation.dart';

/// Coordinates invisible, automatic background data refreshes across all
/// screens so users always see fresh records without visible reload icons.
///
/// Refresh triggers:
/// 1. Switching to a tab after a short cooldown (20s).
/// 2. Re-tapping the currently active bottom navigation tab (immediate silent sync).
/// 3. Returning to the app from the background (AppLifecycleState.resumed).
/// 4. Any local create / update / delete mutation via [notifyDataChanged].
/// 5. Native pull-to-refresh ([RefreshIndicator]) on scrollable views.
class AppRefreshService {
  AppRefreshService._();

  /// Emits when a tab switch, active-tab re-tap, or foreground resume
  /// requests a silent refresh.
  static final ValueNotifier<int> tabRefreshTick = ValueNotifier<int>(0);

  /// Target bottom-navigation tab index for [tabRefreshTick], or `-1` when
  /// the refresh applies to whichever tab/screen is currently mounted.
  static int lastTargetTabIndex = -1;

  /// Emits whenever local business data changes (invoices, quotations,
  /// receipts, expenses, customers, profile) so other mounted screens
  /// silently stay in sync.
  static final ValueNotifier<int> dataVersion = ValueNotifier<int>(0);

  static final Map<int, DateTime> _lastTabSyncAt = {};
  static DateTime? _lastResumeSyncAt;

  static const Duration _tabSyncCooldown = Duration(seconds: 20);
  static const Duration _resumeSyncCooldown = Duration(seconds: 15);

  /// Triggers a silent refresh for [tabIndex].
  /// When [reselected] is true (user tapped the already-active tab), bypasses cooldown.
  static void triggerTabRefresh(int tabIndex, {bool reselected = false}) {
    final now = DateTime.now();
    final last = _lastTabSyncAt[tabIndex];
    if (!reselected && last != null && now.difference(last) < _tabSyncCooldown) {
      return;
    }
    _lastTabSyncAt[tabIndex] = now;
    lastTargetTabIndex = tabIndex;
    tabRefreshTick.value++;
  }

  /// Triggers a silent refresh when the app returns to the foreground.
  static void triggerForegroundResume() {
    final now = DateTime.now();
    if (_lastResumeSyncAt != null &&
        now.difference(_lastResumeSyncAt!) < _resumeSyncCooldown) {
      return;
    }
    _lastResumeSyncAt = now;
    lastTargetTabIndex = -1;
    tabRefreshTick.value++;
  }

  /// Notifies mounted screens that underlying records changed so they can
  /// silently refresh from Supabase without requiring manual reloads.
  static void notifyDataChanged() {
    _lastTabSyncAt.clear();
    dataVersion.value++;
  }

  /// Returns whether a screen assigned to [tabIndex] should react to the
  /// most recent [tabRefreshTick].
  static bool matchesTab(int tabIndex) {
    return lastTargetTabIndex == -1 || lastTargetTabIndex == tabIndex;
  }
}
