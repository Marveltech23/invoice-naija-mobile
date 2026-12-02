import 'package:flutter/foundation.dart';
import '../models/invoice.dart';
import 'local_cache_service.dart';

/// Result of evaluating whether the user must complete a due-invoice
/// or weekly pending-invoice reconciliation check.
class ReconciliationCheckResult {
  final bool isRequired;
  final bool isWeeklyAuditCycleDue;
  final List<Invoice> dueOrOverdueInvoices;
  final List<Invoice> otherPendingInvoices;
  final List<Invoice> mandatoryInvoices;
  final DateTime? lastAuditAt;
  final DateTime nextAuditDueAt;
  final String headline;
  final String reason;

  const ReconciliationCheckResult({
    required this.isRequired,
    required this.isWeeklyAuditCycleDue,
    required this.dueOrOverdueInvoices,
    required this.otherPendingInvoices,
    required this.mandatoryInvoices,
    required this.lastAuditAt,
    required this.nextAuditDueAt,
    required this.headline,
    required this.reason,
  });

  int get totalUnpaidCount => dueOrOverdueInvoices.length + otherPendingInvoices.length;
  int get dueCount => dueOrOverdueInvoices.length;
  int get mandatoryCount => mandatoryInvoices.length;

  double get dueTotalAmount =>
      dueOrOverdueInvoices.fold(0.0, (acc, inv) => acc + (inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount));

  double get mandatoryTotalAmount =>
      mandatoryInvoices.fold(0.0, (acc, inv) => acc + (inv.balanceDue > 0 ? inv.balanceDue : inv.totalAmount));
}

/// Core rules engine for due-date detection and mandatory weekly pending-invoice
/// record checks so businesses always maintain accurate financial records.
class WeeklyReconciliationService {
  static const int weeklyCycleDays = 7;
  static const int defaultPaymentTermDays = 14;

  /// Increments whenever an audit completes so all mounted tabs (Dashboard, Settings)
  /// immediately reflect the latest verified status without manual refresh.
  static final ValueNotifier<int> auditVersion = ValueNotifier<int>(0);

  /// Normalizes a DateTime to local calendar midnight (year, month, day).
  static DateTime dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  /// Resolves an invoice's effective due date, falling back to createdAt + 14 days
  /// for legacy invoices that did not store an explicit due_date.
  static DateTime effectiveDueDate(Invoice invoice) {
    return invoice.dueDate ??
        invoice.createdAt.add(const Duration(days: defaultPaymentTermDays));
  }

  /// Returns true if the invoice is open/unpaid and its due date has arrived or passed.
  static bool isDueOrOverdue(Invoice invoice, {DateTime? now}) {
    if (!invoice.isOpenUnpaid) return false;
    if (invoice.status.toLowerCase() == 'overdue') return true;
    final today = dateOnly(now ?? DateTime.now());
    final dueDay = dateOnly(effectiveDueDate(invoice));
    return !dueDay.isAfter(today);
  }

  /// Calendar days past due:
  /// - `0` => Due today
  /// - `> 0` => Overdue by N days
  /// - `< 0` => Due in |N| days
  static int daysPastDue(Invoice invoice, {DateTime? now}) {
    final today = dateOnly(now ?? DateTime.now());
    final dueDay = dateOnly(effectiveDueDate(invoice));
    return today.difference(dueDay).inDays;
  }

  /// Human-readable urgency label for an unpaid invoice.
  static String dueBadgeLabel(Invoice invoice, {DateTime? now}) {
    final diff = daysPastDue(invoice, now: now);
    if (diff == 0) return 'DUE TODAY';
    if (diff == 1) return '1 DAY OVERDUE';
    if (diff > 1) return '$diff DAYS OVERDUE';
    final remaining = -diff;
    if (remaining == 1) return 'DUE TOMORROW';
    return 'DUE IN $remaining DAYS';
  }

  /// Pure evaluation function (easily unit-testable) that determines:
  /// 1. Which pending invoices have reached their due date.
  /// 2. Whether the mandatory 7-day weekly record check is due.
  /// 3. The exact list of invoices the user must confirm (Paid or Still Pending).
  static ReconciliationCheckResult evaluate({
    required List<Invoice> invoices,
    required DateTime? lastAuditAt,
    required Map<String, DateTime> confirmedPendingMap,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    final unpaid = invoices.where((inv) => inv.isOpenUnpaid).toList();

    final dueOrOverdue = <Invoice>[];
    final otherPending = <Invoice>[];

    for (final inv in unpaid) {
      if (isDueOrOverdue(inv, now: currentTime)) {
        dueOrOverdue.add(inv);
      } else {
        otherPending.add(inv);
      }
    }

    // Sort due/overdue oldest due date first (most overdue at the top)
    dueOrOverdue.sort((a, b) {
      final aDate = a.dueDate ?? a.createdAt;
      final bDate = b.dueDate ?? b.createdAt;
      return aDate.compareTo(bDate);
    });

    // Sort upcoming pending earliest due date first
    otherPending.sort((a, b) {
      final aDate = a.dueDate ?? a.createdAt;
      final bDate = b.dueDate ?? b.createdAt;
      return aDate.compareTo(bDate);
    });

    final nextAuditDueAt = lastAuditAt == null
        ? currentTime
        : lastAuditAt.add(const Duration(days: weeklyCycleDays));

    if (unpaid.isEmpty) {
      return ReconciliationCheckResult(
        isRequired: false,
        isWeeklyAuditCycleDue: false,
        dueOrOverdueInvoices: const [],
        otherPendingInvoices: const [],
        mandatoryInvoices: const [],
        lastAuditAt: lastAuditAt,
        nextAuditDueAt: nextAuditDueAt,
        headline: 'All Invoices Settled',
        reason: 'You have no pending invoices awaiting confirmation.',
      );
    }

    final isWeeklyDue = lastAuditAt == null ||
        currentTime.difference(lastAuditAt).inDays >= weeklyCycleDays;

    // Due/overdue invoices that haven't been confirmed AFTER their due date within the last 7 days
    final unconfirmedDue = dueOrOverdue.where((inv) {
      final confirmedAt = confirmedPendingMap[inv.id];
      if (confirmedAt == null) return true;
      // If user confirmed it BEFORE its due date actually arrived, require fresh confirmation now!
      if (dateOnly(confirmedAt).isBefore(dateOnly(effectiveDueDate(inv)))) {
        return true;
      }
      // If 7+ days have passed since last confirmation, require fresh confirmation!
      return currentTime.difference(confirmedAt).inDays >= weeklyCycleDays;
    }).toList();

    if (isWeeklyDue) {
      // Weekly mandatory record check: include all due/overdue + all other open pending invoices
      final mandatory = <Invoice>[...dueOrOverdue, ...otherPending];
      final duePrefix = dueOrOverdue.isNotEmpty
          ? '${dueOrOverdue.length} invoice${dueOrOverdue.length == 1 ? '' : 's'} reached due date & '
          : '';
      return ReconciliationCheckResult(
        isRequired: true,
        isWeeklyAuditCycleDue: true,
        dueOrOverdueInvoices: dueOrOverdue,
        otherPendingInvoices: otherPending,
        mandatoryInvoices: mandatory,
        lastAuditAt: lastAuditAt,
        nextAuditDueAt: nextAuditDueAt,
        headline: 'Weekly Record Check Required',
        reason:
            '$duePrefix${mandatory.length} pending invoice${mandatory.length == 1 ? '' : 's'} need your confirmation (Paid or Still Pending) to keep your weekly records accurate.',
      );
    }

    if (unconfirmedDue.isNotEmpty) {
      return ReconciliationCheckResult(
        isRequired: true,
        isWeeklyAuditCycleDue: false,
        dueOrOverdueInvoices: dueOrOverdue,
        otherPendingInvoices: otherPending,
        mandatoryInvoices: unconfirmedDue,
        lastAuditAt: lastAuditAt,
        nextAuditDueAt: nextAuditDueAt,
        headline: 'Due Date Reached — Confirm Status',
        reason:
            '${unconfirmedDue.length} pending invoice${unconfirmedDue.length == 1 ? ' has' : 's have'} reached due date. Please confirm whether each has been paid or is still pending.',
      );
    }

    return ReconciliationCheckResult(
      isRequired: false,
      isWeeklyAuditCycleDue: false,
      dueOrOverdueInvoices: dueOrOverdue,
      otherPendingInvoices: otherPending,
      mandatoryInvoices: const [],
      lastAuditAt: lastAuditAt,
      nextAuditDueAt: nextAuditDueAt,
      headline: 'Weekly Records Verified',
      reason: 'Your pending invoice records are up to date for this week.',
    );
  }

  /// Convenience wrapper loading persisted timestamps for [userId] from LocalCacheService.
  static ReconciliationCheckResult evaluateForUser({
    required String userId,
    required List<Invoice> invoices,
    DateTime? now,
  }) {
    final lastAudit = LocalCacheService.getLastWeeklyAuditAt(userId);
    final confirmedMap = LocalCacheService.getConfirmedPendingMap(userId);
    return evaluate(
      invoices: invoices,
      lastAuditAt: lastAudit,
      confirmedPendingMap: confirmedMap,
      now: now,
    );
  }

  /// Records completion of a reconciliation session:
  /// - Stores confirmation timestamp for every invoice confirmed as Still Pending.
  /// - Removes paid invoice IDs from the confirmed-pending map.
  /// - Updates `lastWeeklyAuditAt` when a full weekly audit (or full manual review) completes.
  static Future<void> recordAuditCompletion({
    required String userId,
    required List<String> confirmedPendingIds,
    required List<String> markedPaidIds,
    required bool markWeeklyCycleComplete,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    final map = LocalCacheService.getConfirmedPendingMap(userId);

    for (final id in markedPaidIds) {
      map.remove(id);
    }
    for (final id in confirmedPendingIds) {
      map[id] = timestamp;
    }

    await LocalCacheService.saveConfirmedPendingMap(userId, map);

    if (markWeeklyCycleComplete) {
      await LocalCacheService.setLastWeeklyAuditAt(userId, timestamp);
    }

    auditVersion.value++;
  }
}
