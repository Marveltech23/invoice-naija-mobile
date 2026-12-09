import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoicenaija_mobile/screens/whatsapp_assistant_screen.dart';
import 'package:invoicenaija_mobile/services/whatsapp_service.dart';

void main() {
  group('WhatsApp Assistant Mobile UI & Models', () {
    test('WhatsAppLinkState parses verified link and format preference cleanly', () {
      final state = WhatsAppLinkState.fromJson({
        'migrationReady': true,
        'botConfigured': true,
        'botPhone': '2348026868832',
        'botPhoneDisplay': '+234 802 686 8832',
        'link': {
          'phoneE164': '2348031234567',
          'phoneDisplay': '+234 803 123 4567',
          'businessProfileId': 'biz-123',
          'isActive': true,
          'isVerified': true,
          'preferredFormat': 'image',
        },
      });

      expect(state.migrationReady, isTrue);
      expect(state.botConfigured, isTrue);
      expect(state.botPhone, '2348026868832');
      expect(state.link?.isVerified, isTrue);
      expect(state.link?.preferredFormat, 'image');
      expect(state.link?.phoneDisplay, '+234 803 123 4567');
    });

    testWidgets('WhatsAppAssistantScreen renders cleanly at narrow 320px width without overflow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: WhatsAppAssistantScreen(
            initialPhone: '+234 803 123 4567',
            skipInitialFetch: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('WhatsApp Invoice Bot'), findsOneWidget);
      expect(find.text('Generate Link Code'), findsOneWidget);
      expect(find.text('Ask Each Time'), findsOneWidget);
      expect(find.text('PDF Document'), findsOneWidget);
      expect(find.text('Image (PNG)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
