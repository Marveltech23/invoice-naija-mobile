import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../services/error_logger_service.dart';

class NetworkErrorHelper {
  /// Detects whether an exception is network/connectivity related
  static bool isNetworkError(dynamic error) {
    if (error is SocketException) return true;
    final err = error.toString().toLowerCase();
    return err.contains('socketexception') ||
        err.contains('failed host lookup') ||
        err.contains('clientexception') ||
        err.contains('networkrequestfailed') ||
        err.contains('timeoutexception') ||
        err.contains('connection refused') ||
        err.contains('no address associated') ||
        err.contains('network is unreachable') ||
        err.contains('connection abort') ||
        err.contains('connection reset') ||
        err.contains('os error') ||
        err.contains('network error');
  }

  /// Logs the full raw exception for developers/admins and returns a masked,
  /// user-safe message with a traceable Error ID (never leaking raw technical errors).
  static String getFriendlyMessage(
    dynamic error, {
    StackTrace? stackTrace,
    String context = 'mobile_app',
    String fallbackMessage = 'Something went wrong. Please try again.',
  }) {
    if (isNetworkError(error)) {
      ErrorLoggerService.maskAndLog(
        error,
        stackTrace: stackTrace,
        context: context,
        fallbackMessage: fallbackMessage,
        sendToRemoteLog: false, // Device is offline; log locally only
      );
      return 'No internet connection detected. Please check your Wi-Fi or mobile data.';
    }

    return ErrorLoggerService.handleError(
      error,
      stackTrace: stackTrace,
      context: context,
      fallbackMessage: fallbackMessage,
    );
  }

  /// Shows a clean, polished network offline UI modal
  static Future<void> showOfflineModal(BuildContext context, {VoidCallback? onRetry}) async {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
              child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Handle pill
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppConstants.slate300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),

              // Offline Icon
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.amber.shade200, width: 2),
                ),
                child: Icon(Icons.wifi_off_rounded, color: Colors.amber.shade800, size: 32),
              ),
              const SizedBox(height: 16),

              Text(
                'No Internet Connection',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppConstants.slate900,
                ),
              ),
              const SizedBox(height: 8),

              Text(
                'InvoiceNaija couldn\'t connect to the server. Please check your mobile data or Wi-Fi connection and try again.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  color: AppConstants.slate600,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: const BorderSide(color: AppConstants.slate300),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(
                        'Dismiss',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w600,
                          color: AppConstants.slate700,
                        ),
                      ),
                    ),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onRetry();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          'Try Again',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
              ),
            ),
          ),
        );
      },
    );
  }
}
