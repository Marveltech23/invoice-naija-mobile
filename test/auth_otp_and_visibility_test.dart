import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoicenaija_mobile/screens/forgot_password_screen.dart';
import 'package:invoicenaija_mobile/screens/login_screen.dart';
import 'package:invoicenaija_mobile/screens/signup_screen.dart';
import 'package:invoicenaija_mobile/services/error_logger_service.dart';

void main() {
  group('Password Visibility Toggles & Auth OTP Screens', () {
    testWidgets('LoginScreen has password visibility toggle and Forgot password button',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.byIcon(Icons.visibility_off_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.visibility_off_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.visibility_rounded), findsOneWidget);
    });

    testWidgets('SignupScreen has visibility toggles on both Password and Confirm Password',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SignupScreen()));

      expect(find.byIcon(Icons.visibility_off_rounded), findsNWidgets(2));

      await tester.tap(find.byIcon(Icons.visibility_off_rounded).first);
      await tester.pump();
      expect(find.byIcon(Icons.visibility_rounded), findsOneWidget);
      expect(find.byIcon(Icons.visibility_off_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.visibility_off_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.visibility_rounded), findsNWidgets(2));
    });

    testWidgets('ForgotPasswordScreen renders email step and validation cleanly',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ForgotPasswordScreen(initialEmail: 'owner@marvabtech.com'),
        ),
      );

      expect(find.text('Reset Password'), findsOneWidget);
      expect(find.text('Send 6-Digit Reset Code'), findsOneWidget);
      expect(find.text('owner@marvabtech.com'), findsOneWidget);
    });

    test('ErrorLoggerService allowlists OTP expiry and rate-limit errors cleanly', () {
      final expired = ErrorLoggerService.maskAndLog(
        Exception('AuthApiException: Token has expired or is invalid (otp_expired)'),
        context: 'signup_verify_otp',
      );
      expect(expired.userMessage, contains('invalid or expired'));
      expect(expired.isAllowlistedUserMessage, isTrue);

      final throttled = ErrorLoggerService.maskAndLog(
        Exception('AuthApiException: For security purposes, you can only request this after 45 seconds'),
        context: 'signup_resend_otp',
      );
      expect(throttled.userMessage, contains('wait a moment'));
      expect(throttled.isAllowlistedUserMessage, isTrue);
    });
  });
}
