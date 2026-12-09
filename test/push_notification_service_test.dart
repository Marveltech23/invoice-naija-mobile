import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:invoicenaija_mobile/services/local_cache_service.dart';
import 'package:invoicenaija_mobile/services/notification_service.dart';
import 'package:invoicenaija_mobile/services/push_notification_service.dart';

void main() {
  group('PushNotificationService payload extraction', () {
    test('prefers explicit payload field when non-empty', () {
      expect(
        PushNotificationService.extractNotificationPayload({
          'payload': 'due_invoice:inv-123',
          'type': 'weekly_audit',
        }),
        'due_invoice:inv-123',
      );
    });

    test('maps typed due_invoice and overdue_invoice payloads with ids', () {
      expect(
        PushNotificationService.extractNotificationPayload({
          'type': 'due_invoice',
          'id': 'inv-1',
        }),
        'due_invoice:inv-1',
      );
      expect(
        PushNotificationService.extractNotificationPayload({
          'type': 'overdue_invoice',
          'entity_id': 'inv-2',
        }),
        'overdue_invoice:inv-2',
      );
    });

    test('maps quotation, subscription, and admin message types cleanly', () {
      expect(
        PushNotificationService.extractNotificationPayload({
          'type': 'expiring_quote',
          'id': 'q-9',
        }),
        'expiring_quote:q-9',
      );
      expect(
        PushNotificationService.extractNotificationPayload({
          'type': 'subscription_renewal',
        }),
        InvoiceNotificationService.subscriptionRenewalPayload,
      );
      expect(
        PushNotificationService.extractNotificationPayload({
          'type': 'admin_message',
          'id': 'msg-42',
        }),
        'admin_message:msg-42',
      );
      expect(
        PushNotificationService.extractNotificationPayload({
          'type': 'admin_messages',
        }),
        InvoiceNotificationService.adminMessagesInboxPayload,
      );
    });

    test('falls back to weekly_audit when payload is missing', () {
      expect(
        PushNotificationService.extractNotificationPayload({}),
        'weekly_audit',
      );
    });
  });

  group('PushNotificationService content extraction for on_termination / data-only messages', () {
    test('returns null when both notification block and data title/body are empty', () {
      expect(
        PushNotificationService.extractNotificationContent({'payload': 'weekly_audit'}),
        isNull,
      );
    });

    test('extracts data-only title and body for background/terminated display', () {
      final content = PushNotificationService.extractNotificationContent({
        'title': 'Invoice INV-042 Due Today',
        'body': '₦150,000 from Zenith Foods is due today.',
        'type': 'due_invoice',
        'id': 'inv-42',
      });
      expect(content, isNotNull);
      expect(content!.title, 'Invoice INV-042 Due Today');
      expect(content.body, '₦150,000 from Zenith Foods is due today.');
      expect(content.payload, 'due_invoice:inv-42');
    });

    test('prefers notification block title/body when present', () {
      final content = PushNotificationService.extractNotificationContent(
        {'payload': 'subscription_renewal'},
        notificationTitle: 'Pro Plan Expiring Soon',
        notificationBody: 'Your Pro plan expires in 3 days.',
      );
      expect(content, isNotNull);
      expect(content!.title, 'Pro Plan Expiring Soon');
      expect(content.body, 'Your Pro plan expires in 3 days.');
      expect(content.payload, InvoiceNotificationService.subscriptionRenewalPayload);
    });

    test('generates positive deterministic Android notification IDs', () {
      final idA = PushNotificationService.stableNotificationId('msg-alpha');
      final idB = PushNotificationService.stableNotificationId('msg-alpha');
      final idC = PushNotificationService.stableNotificationId('msg-beta');
      expect(idA, equals(idB));
      expect(idA, greaterThanOrEqualTo(4000));
      expect(idA, isNot(equals(idC)));
    });
  });

  group('InvoiceNotificationService push channel & payload parsing', () {
    test('parses generic invoice: and due_invoice: prefixes', () {
      expect(InvoiceNotificationService.parseInvoicePayload('invoice:abc'), 'abc');
      expect(InvoiceNotificationService.parseInvoicePayload('due_invoice:def'), 'def');
      expect(InvoiceNotificationService.parseInvoicePayload('overdue_invoice:ghi'), 'ghi');
    });

    test('matches AndroidManifest default FCM channel id', () {
      expect(InvoiceNotificationService.pushChannelId, 'invoicenaija_push_alerts');
    });
  });

  group('LocalCacheService one-time welcome push guard', () {
    test('marks and persists welcome push per user across cache clears', () async {
      SharedPreferences.setMockInitialValues({});
      await LocalCacheService.init();

      expect(await LocalCacheService.hasSentWelcomePush('new-user-1'), isFalse);
      await LocalCacheService.markWelcomePushSent('new-user-1');
      expect(await LocalCacheService.hasSentWelcomePush('new-user-1'), isTrue);

      // Logout clears entity caches, but keeps one-time welcome flag so re-login does not re-trigger.
      await LocalCacheService.clearAll();
      expect(await LocalCacheService.hasSentWelcomePush('new-user-1'), isTrue);
      expect(await LocalCacheService.hasSentWelcomePush('another-user-2'), isFalse);
    });
  });
}
