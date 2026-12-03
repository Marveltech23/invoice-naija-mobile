import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/theme.dart';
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
      backgroundColor: AppColors.transparent,
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Handle pill
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Offline Icon (semantic warning tint)
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: AppColors.warningTint,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.warningBorder),
                    ),
                    child: const Icon(Icons.wifi_off_rounded, color: AppColors.warningDark, size: 28),
                  ),
                  const SizedBox(height: 16),

                  Text(
                    'No Internet Connection',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.figtree(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 8),

                  Text(
                    "Couldn't reach InvoiceNaija right now. Check your mobile data or Wi-Fi connection and try again.",
                    textAlign: TextAlign.center,
                    style: GoogleFonts.figtree(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppColors.muted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 24),

                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: AppTheme.buttonHeight,
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppColors.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                              ),
                            ),
                            child: Text(
                              'Dismiss',
                              style: GoogleFonts.figtree(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (onRetry != null) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: AppTheme.buttonHeight,
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                onRetry();
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: AppColors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                                ),
                              ),
                              child: Text(
                                'Try Again',
                                style: GoogleFonts.figtree(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.white,
                                ),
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
