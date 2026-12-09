import 'dart:developer' as developer;
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/constants.dart';
import 'workspace_service.dart';

/// Represents a sanitized, user-safe error result paired with a unique
/// traceable Error ID whose full raw details have been sent to developer logs.
class MaskedError {
  final String errorId;
  final String userMessage;
  final bool isAllowlistedUserMessage;

  const MaskedError({
    required this.errorId,
    required this.userMessage,
    this.isAllowlistedUserMessage = false,
  });
}

/// Centralized error masking & logging service for the mobile app.
///
/// Policy:
/// - Raw exceptions, PostgREST/SQL errors, stack traces, and internal details
///   are strictly for developers/admins — NEVER shown to end users.
/// - Every error is assigned a short, unambiguous Error ID (`ERR-XXXXXX`),
///   logged in full to developer logs + Supabase `client_error_logs` (best-effort),
///   and returned to the UI as a generic user-safe message with that Error ID.
class ErrorLoggerService {
  static const String _idChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final Random _random = Random.secure();

  // Protect Supabase `client_error_logs` from error-loop bloat & oversized payloads
  static const Duration _remoteDedupWindow = Duration(seconds: 60);
  static const int _maxRemoteLogsPerMinute = 15;
  static const int _maxRemoteMessageChars = 1000;
  static const int _maxRemoteStackChars = 1500;
  static final Map<String, DateTime> _recentErrorSignatures = <String, DateTime>{};
  static final List<DateTime> _recentRemoteTimestamps = <DateTime>[];

  /// Pure helper returning true for transient offline/connectivity errors that
  /// should not spam Supabase `client_error_logs`.
  static bool isTransientNetworkError(dynamic error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('connection refused') ||
        msg.contains('connection reset') ||
        msg.contains('connection closed') ||
        msg.contains('handshakeexception') ||
        msg.contains('timeoutexception') ||
        msg.contains('timed out');
  }

  /// Checks whether this error signature should be persisted to Supabase right now
  /// (returns false for transient offline errors, duplicates within 60s, or burst cap).
  static bool shouldPersistRemoteLog({
    required dynamic error,
    required String context,
    String? errorCode,
  }) {
    if (isTransientNetworkError(error)) return false;

    final now = DateTime.now();
    _recentRemoteTimestamps.removeWhere((ts) => now.difference(ts) >= _remoteDedupWindow);
    if (_recentRemoteTimestamps.length >= _maxRemoteLogsPerMinute) {
      return false;
    }

    final raw = error?.toString() ?? 'unknown';
    final prefix = raw.length > 120 ? raw.substring(0, 120) : raw;
    final signature = '$context|${errorCode ?? ''}|$prefix';

    _recentErrorSignatures.removeWhere((_, ts) => now.difference(ts) >= _remoteDedupWindow);
    if (_recentErrorSignatures.containsKey(signature)) {
      return false;
    }

    _recentErrorSignatures[signature] = now;
    _recentRemoteTimestamps.add(now);
    return true;
  }

  /// Resets in-memory error deduplication buckets (used in unit tests).
  static void resetRateLimitState() {
    _recentErrorSignatures.clear();
    _recentRemoteTimestamps.clear();
  }

  /// Generates a short, human-readable Error ID (e.g. `ERR-7K3M9P`).
  static String generateErrorId() {
    final buf = StringBuffer('ERR-');
    for (var i = 0; i < 6; i++) {
      buf.write(_idChars[_random.nextInt(_idChars.length)]);
    }
    return buf.toString();
  }

  /// Extracts a safe allowlisted message ONLY for intentional user-actionable
  /// auth or billing plan prompts (zero technical details). Returns `null` for
  /// all technical/server/database/runtime errors so they are strictly masked.
  static String? _extractSafeAllowlistedMessage(dynamic error) {
    if (error is WorkspaceValidationException) {
      return error.message;
    }

    final lower = error.toString().toLowerCase();

    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid_grant')) {
      return 'Incorrect email or password. Please double-check your login details.';
    }
    if (lower.contains('user already registered') ||
        lower.contains('already exists')) {
      return 'An account with this email already exists. Please log in instead.';
    }
    if (lower.contains('email not confirmed')) {
      return 'Please check your email inbox to confirm your account before logging in.';
    }
    if (lower.contains('otp_expired') ||
        lower.contains('token has expired') ||
        lower.contains('invalid token') ||
        lower.contains('invalid otp')) {
      return 'That verification code is invalid or expired. Tap Resend Code to get a new one.';
    }
    if (lower.contains('over_email_send_rate_limit') ||
        lower.contains('can only request this after') ||
        lower.contains('rate limit')) {
      return 'Please wait a moment before requesting another verification email.';
    }
    if (lower.contains('new password should be different')) {
      return 'Please choose a new password that is different from your previous password.';
    }
    if (lower.contains('3 free starter') ||
        lower.contains('invoice limit') ||
        lower.contains('upgrade to pro')) {
      return AppConstants.allowsDirectPaystack
          ? 'You have reached your 3 free starter invoices. Upgrade to Pro for unlimited generation.'
          : 'You have reached the 3 free starter invoice limit on this account.';
    }
    if (lower.contains('out of invoice units')) {
      return AppConstants.allowsDirectPaystack
          ? 'You have run out of invoice units. Please purchase units or upgrade to Pro.'
          : 'There are 0 paid invoice units remaining on this account.';
    }

    return null;
  }

  /// Logs the full raw error details (for the developer/admin) and returns a
  /// masked user-facing [MaskedError] containing the traceable Error ID.
  static MaskedError maskAndLog(
    dynamic error, {
    StackTrace? stackTrace,
    String context = 'app',
    String fallbackMessage = 'Something went wrong. Please try again.',
    Map<String, dynamic>? metadata,
    bool sendToRemoteLog = true,
  }) {
    final errorId = generateErrorId();
    final rawMessage = error?.toString() ?? 'Unknown error';
    final effectiveStack = stackTrace ?? StackTrace.current;

    String? errorCode;
    Map<String, dynamic> detailsMap = {
      'error_type': error.runtimeType.toString(),
      ...?metadata,
    };

    if (error is PostgrestException) {
      errorCode = error.code;
      detailsMap['pg_message'] = error.message;
      detailsMap['pg_details'] = error.details?.toString();
      detailsMap['pg_hint'] = error.hint;
    } else if (error is AuthException) {
      errorCode = error.statusCode;
      detailsMap['auth_message'] = error.message;
    }

    // 1. Always emit complete structured log to developer console / device logs
    final logLine =
        '[$errorId] platform=mobile context=$context code=${errorCode ?? "none"} error=$rawMessage';
    developer.log(
      logLine,
      name: 'InvoiceNaija.ErrorLog',
      error: error,
      stackTrace: effectiveStack,
      level: 1000,
    );
    debugPrint('[ERROR] $logLine');

    // 2. Fire-and-forget persistence to Supabase `client_error_logs` (admin-readable only,
    //    rate-limited & deduplicated so error loops never bloat Postgres storage)
    if (sendToRemoteLog &&
        error is! WorkspaceValidationException &&
        shouldPersistRemoteLog(error: error, context: context, errorCode: errorCode)) {
      _persistRemoteLog(
        errorId: errorId,
        context: context,
        rawMessage: rawMessage,
        errorCode: errorCode,
        details: detailsMap,
        stackTrace: effectiveStack.toString(),
      );
    }

    // 3. Return allowlisted user-safe message OR strictly masked generic message + Error ID
    final safeMsg = _extractSafeAllowlistedMessage(error);
    if (safeMsg != null) {
      return MaskedError(
        errorId: errorId,
        userMessage: safeMsg,
        isAllowlistedUserMessage: true,
      );
    }

    final cleanFallback = fallbackMessage.trim().endsWith('.')
        ? fallbackMessage.trim()
        : '${fallbackMessage.trim()}.';

    return MaskedError(
      errorId: errorId,
      userMessage: '$cleanFallback (Error ID: $errorId)',
      isAllowlistedUserMessage: false,
    );
  }

  /// Convenience wrapper returning only the user-safe masked string with Error ID.
  static String handleError(
    dynamic error, {
    StackTrace? stackTrace,
    String context = 'app',
    String fallbackMessage = 'Something went wrong. Please try again.',
    Map<String, dynamic>? metadata,
    bool sendToRemoteLog = true,
  }) {
    return maskAndLog(
      error,
      stackTrace: stackTrace,
      context: context,
      fallbackMessage: fallbackMessage,
      metadata: metadata,
      sendToRemoteLog: sendToRemoteLog,
    ).userMessage;
  }

  static Future<void> _persistRemoteLog({
    required String errorId,
    required String context,
    required String rawMessage,
    String? errorCode,
    required Map<String, dynamic> details,
    required String stackTrace,
  }) async {
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;
      await client.from('client_error_logs').insert({
        'error_id': errorId,
        'platform': 'mobile',
        'context': context,
        'user_id': user?.id,
        'user_email': user?.email,
        'screen_or_route': context,
        'error_message': rawMessage.length > _maxRemoteMessageChars
            ? rawMessage.substring(0, _maxRemoteMessageChars)
            : rawMessage,
        'error_code': errorCode,
        'error_details': details,
        'stack_trace': stackTrace.length > _maxRemoteStackChars
            ? stackTrace.substring(0, _maxRemoteStackChars)
            : stackTrace,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // Never throw from error logging (e.g., offline or migration pending)
    }
  }
}
