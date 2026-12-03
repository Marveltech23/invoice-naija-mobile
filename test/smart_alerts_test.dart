import 'package:flutter_test/flutter_test.dart';
import 'package:invoicenaija_mobile/models/invoice.dart';
import 'package:invoicenaija_mobile/models/quotation.dart';
import 'package:invoicenaija_mobile/models/user_profile.dart';
import 'package:invoicenaija_mobile/services/notification_service.dart';

void main() {
  group('Smart Local Alerts Planner', () {
    test('schedules due-date, Day +3, and Day +7 overdue follow-ups for open unpaid invoices only', () {
      final now = DateTime(2026, 12, 3, 10, 0);
      final openInv = Invoice(
        id: 'inv-1',
        invoiceNumber: 'INV-2026-042',
        customerName: 'Dangote Cement',
        items: const [],
        subTotal: 185000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 185000,
        status: 'pending',
        createdAt: DateTime(2026, 12, 1),
        dueDate: DateTime(2026, 12, 6),
      );
      final paidInv = Invoice(
        id: 'inv-2',
        invoiceNumber: 'INV-2026-043',
        customerName: 'Paid Client',
        items: const [],
        subTotal: 50000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 50000,
        status: 'paid',
        createdAt: DateTime(2026, 12, 1),
        dueDate: DateTime(2026, 12, 6),
      );
      final cancelledInv = Invoice(
        id: 'inv-3',
        invoiceNumber: 'INV-2026-044',
        customerName: 'Cancelled Client',
        items: const [],
        subTotal: 50000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 50000,
        status: 'cancelled',
        createdAt: DateTime(2026, 12, 1),
        dueDate: DateTime(2026, 12, 6),
      );

      final plan = InvoiceNotificationService.buildDueAndOverduePlan(
        invoices: [openInv, paidInv, cancelledInv],
        now: now,
      );

      expect(plan.length, 3);
      // Due date 9:00 AM
      expect(plan[0].scheduledAt, DateTime(2026, 12, 6, 9, 0));
      expect(plan[0].title, contains('INV-2026-042'));
      expect(plan[0].body, contains('Dangote Cement'));
      expect(plan[0].payload, 'due_invoice:inv-1');

      // Day +3 overdue 9:00 AM
      expect(plan[1].scheduledAt, DateTime(2026, 12, 9, 9, 0));
      expect(plan[1].title, contains('3 Days Overdue'));
      expect(plan[1].payload, 'overdue_invoice:inv-1');

      // Day +7 overdue 9:00 AM
      expect(plan[2].scheduledAt, DateTime(2026, 12, 13, 9, 0));
      expect(plan[2].title, contains('7 Days Overdue'));
      expect(plan[2].payload, 'overdue_invoice:inv-1');
    });

    test('schedules expiring quotation reminder 2 days before validUntil and skips converted/declined', () {
      final now = DateTime(2026, 12, 3, 10, 0);
      final openQuote = Quotation(
        id: 'q-1',
        quotationNumber: 'QT-019',
        customerName: 'Lagos Logistics',
        items: const [],
        subTotal: 950000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 950000,
        status: 'sent',
        validUntil: DateTime(2026, 12, 8),
        createdAt: DateTime(2026, 12, 1),
      );
      final convertedQuote = Quotation(
        id: 'q-2',
        quotationNumber: 'QT-020',
        customerName: 'Converted Client',
        items: const [],
        subTotal: 200000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 200000,
        status: 'converted',
        convertedInvoiceId: 'inv-99',
        validUntil: DateTime(2026, 12, 8),
        createdAt: DateTime(2026, 12, 1),
      );

      final plan = InvoiceNotificationService.buildExpiringQuotationPlan(
        quotations: [openQuote, convertedQuote],
        now: now,
      );

      expect(plan.length, 1);
      expect(plan.first.scheduledAt, DateTime(2026, 12, 6, 9, 0));
      expect(plan.first.title, contains('QT-019'));
      expect(plan.first.body, contains('in 2 days'));
      expect(plan.first.payload, 'expiring_quote:q-1');
    });

    test('schedules 3-day subscription countdown + expiry day + ongoing weekly renewal reminders', () {
      final now = DateTime(2026, 12, 3, 10, 0);
      final proProfile = UserProfile(
        id: 'u-1',
        email: 'owner@biz.ng',
        role: 'user_pro',
        paymentUnits: -1,
        unitsPurchasedTotal: 0,
        hasActiveProSubscription: true,
        activePlanId: 'pro_monthly',
        planEndsAt: DateTime(2026, 12, 10, 12, 0),
      );

      final plan = InvoiceNotificationService.buildSubscriptionReminderPlan(
        profile: proProfile,
        now: now,
      );

      expect(plan.length, 7);
      // 3d, 2d, 1d, expiry day, +1d, +3d, weekly recurring starting +7d
      expect(plan[0].scheduledAt, DateTime(2026, 12, 7, 9, 0));
      expect(plan[0].title, contains('expires in 3 days'));
      expect(plan[1].scheduledAt, DateTime(2026, 12, 8, 9, 0));
      expect(plan[1].title, contains('expires in 2 days'));
      expect(plan[2].scheduledAt, DateTime(2026, 12, 9, 9, 0));
      expect(plan[2].title, contains('expires tomorrow'));
      expect(plan[3].scheduledAt, DateTime(2026, 12, 10, 9, 0));
      expect(plan[3].title, contains('expires today'));
      expect(plan[4].scheduledAt, DateTime(2026, 12, 11, 9, 0));
      expect(plan[4].title, contains('has expired'));
      expect(plan[5].scheduledAt, DateTime(2026, 12, 13, 9, 0));
      expect(plan[6].scheduledAt, DateTime(2026, 12, 17, 9, 0));
      expect(plan[6].repeatWeekly, isTrue);
      expect(plan.every((s) => s.payload == InvoiceNotificationService.subscriptionRenewalPayload), isTrue);
    });

    test('continues weekly reminder even if subscription already expired over 7 days ago', () {
      final now = DateTime(2026, 12, 20, 14, 0);
      final expiredBiz = UserProfile(
        id: 'u-2',
        email: 'boss@biz.ng',
        role: 'user_free',
        paymentUnits: 0,
        unitsPurchasedTotal: 0,
        hasExpiredPaidPlan: true,
        activePlanId: 'business_monthly',
        planEndsAt: DateTime(2026, 12, 1, 12, 0),
      );

      final plan = InvoiceNotificationService.buildSubscriptionReminderPlan(
        profile: expiredBiz,
        now: now,
      );

      expect(plan.length, 1);
      expect(plan.first.repeatWeekly, isTrue);
      expect(plan.first.scheduledAt, DateTime(2026, 12, 21, 9, 0));
      expect(plan.first.title, contains('Business Workspace plan'));
    });

    test('skips subscription reminders for admins and invited team staff', () {
      final now = DateTime(2026, 12, 3, 10, 0);
      final admin = UserProfile(
        id: 'a-1',
        email: 'admin@biz.ng',
        role: 'admin',
        paymentUnits: -1,
        unitsPurchasedTotal: 0,
        planEndsAt: DateTime(2026, 12, 10),
      );
      final invitedStaff = UserProfile(
        id: 's-1',
        email: 'staff@biz.ng',
        role: 'user_free',
        paymentUnits: 0,
        unitsPurchasedTotal: 0,
        hasActiveBusinessWorkspace: true,
        workspaceRole: 'sales',
        planEndsAt: DateTime(2026, 12, 10),
      );

      expect(
        InvoiceNotificationService.buildSubscriptionReminderPlan(profile: admin, now: now),
        isEmpty,
      );
      expect(
        InvoiceNotificationService.buildSubscriptionReminderPlan(profile: invitedStaff, now: now),
        isEmpty,
      );
    });

    test('computes next Monday 8:30 AM briefing, 1st-of-month summary, and parses all payloads', () {
      // Thursday Dec 3, 2026 10:00 AM -> Monday Dec 7, 2026 8:30 AM
      expect(
        InvoiceNotificationService.nextMondayBriefingTime(DateTime(2026, 12, 3, 10, 0)),
        DateTime(2026, 12, 7, 8, 30),
      );
      // Dec 3, 2026 -> Jan 1, 2027 9:00 AM
      expect(
        InvoiceNotificationService.nextMonthSummaryTime(DateTime(2026, 12, 3, 10, 0)),
        DateTime(2027, 1, 1, 9, 0),
      );

      expect(InvoiceNotificationService.parseInvoicePayload('due_invoice:abc-1'), 'abc-1');
      expect(InvoiceNotificationService.parseInvoicePayload('overdue_invoice:abc-2'), 'abc-2');
      expect(InvoiceNotificationService.parseQuotationPayload('expiring_quote:q-9'), 'q-9');
      expect(InvoiceNotificationService.isSubscriptionPayload('subscription_renewal'), isTrue);
      expect(InvoiceNotificationService.isMonthlySummaryPayload('monthly_summary'), isTrue);
    });
  });
}
