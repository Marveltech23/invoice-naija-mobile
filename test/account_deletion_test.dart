import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:invoicenaija_mobile/core/constants.dart';
import 'package:invoicenaija_mobile/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final fakeSession = Session(
    accessToken: 'jwt-delete-token-123',
    tokenType: 'bearer',
    user: User(
      id: 'user-del-1',
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
      email: 'owner@marvabtech.com',
    ),
  );

  group('Legal URL Constants', () {
    test('uses HTTPS URLs on invoicenaijaapp.com', () {
      expect(AppConstants.privacyPolicyUrl, 'https://www.invoicenaijaapp.com/privacy');
      expect(AppConstants.termsUrl, 'https://www.invoicenaijaapp.com/terms');
      expect(AppConstants.deleteAccountUrl, 'https://www.invoicenaijaapp.com/delete-account');
    });
  });

  group('SupabaseService.deleteOwnAccount', () {
    test('sends authenticated POST to /api/delete-account and succeeds on 200', () async {
      late http.Request captured;
      final mockClient = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'success': true, 'deleted': true}), 200);
      });

      await SupabaseService.deleteOwnAccount(
        password: 'correct-password',
        httpClient: mockClient,
        overrideSession: fakeSession,
        skipReauthForTest: true,
      );

      expect(captured.url.toString(), 'https://www.invoicenaijaapp.com/api/delete-account');
      expect(captured.headers['Authorization'], 'Bearer jwt-delete-token-123');
      expect(jsonDecode(captured.body), {'source': 'mobile'});
    });

    test('throws AccountDeletionException with isActiveStaffBlocked on 409', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': false,
            'code': 'ACTIVE_STAFF_MEMBERS',
            'error': 'Remove active staff first.',
          }),
          409,
        );
      });

      await expectLater(
        () => SupabaseService.deleteOwnAccount(
          password: 'correct-password',
          httpClient: mockClient,
          overrideSession: fakeSession,
          skipReauthForTest: true,
        ),
        throwsA(
          isA<AccountDeletionException>()
              .having((e) => e.isActiveStaffBlocked, 'isActiveStaffBlocked', true)
              .having((e) => e.code, 'code', 'ACTIVE_STAFF_MEMBERS'),
        ),
      );
    });

    test('rejects empty password before calling network', () async {
      var called = false;
      final mockClient = MockClient((request) async {
        called = true;
        return http.Response('{}', 200);
      });

      await expectLater(
        () => SupabaseService.deleteOwnAccount(
          password: '',
          httpClient: mockClient,
          overrideSession: fakeSession,
          skipReauthForTest: true,
        ),
        throwsA(isA<AccountDeletionException>()),
      );
      expect(called, isFalse);
    });
  });
}
