import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoicenaija_mobile/core/constants.dart';
import 'package:invoicenaija_mobile/models/user_profile.dart';
import 'package:invoicenaija_mobile/services/notification_service.dart';
import 'package:invoicenaija_mobile/widgets/plan_upgrade_dialog.dart';

void main() {
  tearDown(() {
    AppConstants.debugAllowDirectPaystackOverride = null;
  });

  group('Distribution Flavor Isolation (Play vs Direct)', () {
    test('defaults allowsDirectPaystack to false for Google Play compliance', () {
      expect(AppConstants.allowsDirectPaystack, isFalse);
    });

    testWidgets('Play flavour hides Paystack & upgrade purchase CTA in PlanUpgradeDialog',
        (tester) async {
      AppConstants.debugAllowDirectPaystackOverride = false;
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PlanUpgradeDialog()),
        ),
      );
      expect(find.text('Choose Plan & Pay Now'), findsNothing);
      expect(find.textContaining('Paystack'), findsNothing);
      expect(find.text('OK'), findsOneWidget);

      // Using static show(...) factory in Play mode produces neutral OK button
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => PlanUpgradeDialog.show(ctx),
              child: const Text('Trigger'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Trigger'));
      await tester.pumpAndSettle();
      expect(find.text('Plan Limit Reached'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
      expect(find.text('Choose Plan & Pay Now'), findsNothing);
      expect(find.textContaining('Paystack'), findsNothing);
    });

    testWidgets('Direct flavour shows Paystack checkout CTA in PlanUpgradeDialog',
        (tester) async {
      AppConstants.debugAllowDirectPaystackOverride = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => PlanUpgradeDialog.show(ctx),
              child: const Text('Trigger'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Trigger'));
      await tester.pumpAndSettle();
      expect(find.text('Upgrade Your Plan'), findsOneWidget);
      expect(find.text('Choose Plan & Pay Now'), findsOneWidget);
    });

    test('Play flavour neutralizes Paystack and external website wording in profile & notifications',
        () {
      AppConstants.debugAllowDirectPaystackOverride = false;
      final exhaustedPayg = UserProfile(
        id: 'u1',
        email: 'user@example.com',
        role: 'user_free',
        paymentUnits: 0,
        unitsPurchasedTotal: 10,
      );
      expect(exhaustedPayg.planDescription.toLowerCase(), isNot(contains('paystack')));

      final now = DateTime(2026, 12, 7, 8, 0);
      final proProfile = UserProfile(
        id: 'u2',
        email: 'pro@example.com',
        role: 'user_pro',
        paymentUnits: -1,
        unitsPurchasedTotal: 0,
        proEndsAt: DateTime(2026, 12, 10, 18, 0),
        hasActiveProSubscription: true,
        activePlanId: 'pro_monthly',
        planEndsAt: DateTime(2026, 12, 10, 18, 0),
      );
      final specs = InvoiceNotificationService.buildSubscriptionReminderPlan(
        profile: proProfile,
        now: now,
      );
      expect(specs, isNotEmpty);
      for (final s in specs) {
        expect(s.body.toLowerCase(), isNot(contains('invoicenaijaapp.com')));
        expect(s.body.toLowerCase(), isNot(contains('paystack')));
      }
    });
  });
}
