import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../services/paystack_service.dart';

class PaystackCheckoutOutcome {
  final bool completed;
  final bool cancelled;
  final bool pendingReconciliation;
  final String? reference;
  final String? message;

  const PaystackCheckoutOutcome({
    this.completed = false,
    this.cancelled = false,
    this.pendingReconciliation = false,
    this.reference,
    this.message,
  });
}

class PaystackCheckoutScreen extends StatefulWidget {
  final PaystackPurchaseOption option;
  final PaystackInitSession initSession;

  const PaystackCheckoutScreen({
    super.key,
    required this.option,
    required this.initSession,
  });

  @override
  State<PaystackCheckoutScreen> createState() => _PaystackCheckoutScreenState();
}

class _PaystackCheckoutScreenState extends State<PaystackCheckoutScreen> {
  late final WebViewController _controller;
  double _loadProgress = 0.1;
  bool _verifying = false;
  bool _handledCompletion = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.surface)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _loadProgress = (progress / 100.0).clamp(0.0, 1.0));
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri != null) {
              final callbackRef = PaystackService.extractReferenceFromCallbackUri(uri);
              if (callbackRef != null) {
                final resolvedRef = callbackRef.isNotEmpty
                    ? callbackRef
                    : widget.initSession.reference;
                _verifyAndFinish(resolvedRef);
                return NavigationDecision.prevent;
              }

              if (uri.scheme != 'http' && uri.scheme != 'https') {
                launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
                return NavigationDecision.prevent;
              }
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) {
            if (!mounted || _verifying || _handledCompletion) return;
            if (error.isForMainFrame ?? true) {
              setState(() {
                _statusMessage =
                    'Connection issue loading Paystack. Check your internet and tap Retry below.';
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.initSession.authorizationUrl));
  }

  Future<void> _verifyAndFinish(String reference, {bool manualTrigger = false}) async {
    if (_verifying || _handledCompletion) return;
    setState(() {
      _verifying = true;
      _statusMessage = 'Confirming payment with Paystack...';
    });

    try {
      final result = await PaystackService.verifyAndActivatePayment(
        reference: reference,
        option: widget.option,
      );

      if (!mounted) return;

      if (result.verified && result.activated) {
        _handledCompletion = true;
        Navigator.of(context).pop(
          PaystackCheckoutOutcome(
            completed: true,
            reference: reference,
            message: 'Payment verified and activated!',
          ),
        );
        return;
      }

      if (result.verified && !result.activated) {
        final recon = await PaystackService.autoReconcilePendingPayments();
        if (!mounted) return;
        if (recon.reconciledCount > 0) {
          _handledCompletion = true;
          Navigator.of(context).pop(
            PaystackCheckoutOutcome(
              completed: true,
              reference: reference,
              message: recon.message,
            ),
          );
          return;
        }
        _handledCompletion = true;
        Navigator.of(context).pop(
          PaystackCheckoutOutcome(
            pendingReconciliation: true,
            reference: reference,
            message: result.message ??
                'Payment received! Activation is finalizing — tap "Check Pending Payment" in a few seconds if it doesn\'t reflect automatically.',
          ),
        );
        return;
      }

      setState(() {
        _verifying = false;
        _statusMessage = manualTrigger
            ? 'Payment not confirmed yet. Complete payment inside Paystack above, then tap Verify again.'
            : (result.message ?? 'Payment has not been confirmed yet.');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _statusMessage =
            'Could not verify right now. If you have already been debited, tap Verify Payment again.';
      });
    }
  }

  Future<void> _handleClosePressed() async {
    if (_verifying || _handledCompletion) return;
    final navigator = Navigator.of(context);
    // Silently check once on close in case the user completed bank transfer without hitting redirect
    setState(() {
      _verifying = true;
      _statusMessage = 'Checking payment status...';
    });

    try {
      final check = await PaystackService.verifyAndActivatePayment(
        reference: widget.initSession.reference,
        option: widget.option,
      );
      if (!mounted) return;
      if (check.verified && check.activated) {
        _handledCompletion = true;
        navigator.pop(
          PaystackCheckoutOutcome(
            completed: true,
            reference: widget.initSession.reference,
            message: 'Payment confirmed and activated!',
          ),
        );
        return;
      }
    } catch (_) {}

    if (!mounted) return;
    navigator.pop(
      PaystackCheckoutOutcome(
        cancelled: true,
        reference: widget.initSession.reference,
        message: 'Checkout closed.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final amountText = AppConstants.formatNaira(widget.initSession.amountNaira);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleClosePressed();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.ink,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Close Checkout',
            onPressed: _verifying ? null : _handleClosePressed,
          ),
          titleSpacing: 0,
          title: Row(
            children: [
              const Icon(Icons.lock_rounded, size: 17, color: AppColors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Paystack Checkout',
                      style: GoogleFonts.figtree(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${widget.option.title} · $amountText',
                      style: GoogleFonts.figtree(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: (_loadProgress < 1.0 || _verifying)
                ? LinearProgressIndicator(
                    value: _verifying ? null : _loadProgress,
                    minHeight: 3,
                    backgroundColor: AppColors.border,
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                  )
                : const Divider(height: 1, thickness: 1, color: AppColors.border),
          ),
        ),
        body: Stack(
          children: [
            Column(
              children: [
                if (_statusMessage != null && !_verifying)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: const BoxDecoration(
                      color: AppColors.warningTint,
                      border: Border(bottom: BorderSide(color: AppColors.warningBorder)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline_rounded,
                            size: 18, color: AppColors.warningDark),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _statusMessage!,
                            style: GoogleFonts.figtree(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.warningDark,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setState(() => _statusMessage = null);
                            _controller.reload();
                          },
                          child: Text(
                            'Retry',
                            style: GoogleFonts.figtree(
                              fontWeight: FontWeight.w700,
                              color: AppColors.warningDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: WebViewWidget(controller: _controller),
                ),
                SafeArea(
                  top: false,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Paid via Transfer or USSD?',
                                style: GoogleFonts.figtree(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                              Text(
                                widget.initSession.email,
                                style: GoogleFonts.figtree(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.muted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: _verifying
                              ? null
                              : () => _verifyAndFinish(
                                    widget.initSession.reference,
                                    manualTrigger: true,
                                  ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primaryDeep,
                            backgroundColor: AppColors.primaryTint,
                            side: const BorderSide(color: AppColors.primaryTintBorder),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                          child: Text(
                            'Verify Payment',
                            style: GoogleFonts.figtree(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (_verifying)
              Container(
                color: Colors.black.withValues(alpha: 0.45),
                child: Center(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 32),
                    padding: const EdgeInsets.all(24),
                    decoration: AppTheme.flatCard(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: AppColors.primary),
                        const SizedBox(height: 16),
                        Text(
                          _statusMessage ?? 'Confirming payment...',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.figtree(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
