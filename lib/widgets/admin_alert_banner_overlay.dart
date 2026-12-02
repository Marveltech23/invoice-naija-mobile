import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../models/admin_message.dart';
import '../screens/messages_screen.dart';

/// Native-style top slide-down heads-up alert notification banner for Mobile.
/// Appears over any active tab when a new admin broadcast or direct message
/// arrives, giving haptic feedback and one-tap open to read in full.
class AdminAlertBannerOverlay extends StatefulWidget {
  final AdminMessage? message;
  final void Function(AdminMessage message) onTapRead;
  final VoidCallback onDismiss;

  const AdminAlertBannerOverlay({
    super.key,
    required this.message,
    required this.onTapRead,
    required this.onDismiss,
  });

  @override
  State<AdminAlertBannerOverlay> createState() =>
      _AdminAlertBannerOverlayState();
}

class _AdminAlertBannerOverlayState extends State<AdminAlertBannerOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slideAnimation;
  late final Animation<double> _fadeAnimation;
  Timer? _autoDismissTimer;
  String? _lastAlertId;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 200),
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -1.15),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    );

    if (widget.message != null) {
      _triggerPresentation(widget.message!);
    }
  }

  @override
  void didUpdateWidget(covariant AdminAlertBannerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.message;
    if (next != null && next.id != _lastAlertId) {
      _triggerPresentation(next);
    } else if (next == null && oldWidget.message != null) {
      _autoDismissTimer?.cancel();
      _lastAlertId = null;
      _controller.reverse();
    }
  }

  void _triggerPresentation(AdminMessage msg) {
    _lastAlertId = msg.id;
    _autoDismissTimer?.cancel();
    HapticFeedback.mediumImpact();
    _controller.forward(from: 0);
    _autoDismissTimer = Timer(const Duration(seconds: 9), () {
      if (mounted) {
        _dismissWithAnimation();
      }
    });
  }

  Future<void> _dismissWithAnimation() async {
    _autoDismissTimer?.cancel();
    if (_controller.status == AnimationStatus.forward ||
        _controller.status == AnimationStatus.completed) {
      await _controller.reverse();
    }
    if (mounted) {
      widget.onDismiss();
    }
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.message;
    if (msg == null) return const SizedBox.shrink();

    final visual = adminMessageVisualFor(msg.category);
    final isUrgent = msg.category.toLowerCase() == 'urgent';

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: SlideTransition(
          position: _slideAnimation,
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: Dismissible(
              key: ValueKey('admin-alert-${msg.id}'),
              direction: DismissDirection.up,
              onDismissed: (_) {
                _autoDismissTimer?.cancel();
                widget.onDismiss();
              },
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    _autoDismissTimer?.cancel();
                    widget.onTapRead(msg);
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isUrgent
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF334155),
                        width: isUrgent ? 1.4 : 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: visual.fg.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: visual.fg.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Icon(
                            visual.icon,
                            size: 20,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${AppConstants.appName} · ${msg.categoryLabel}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFF4ADE80),
                                        letterSpacing: 0.2,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'now',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: AppConstants.slate400,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                msg.title,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                msg.body,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: const Color(0xFFCBD5E1),
                                  height: 1.3,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'Tap to read message',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF86EFAC),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 30,
                            minHeight: 30,
                          ),
                          padding: EdgeInsets.zero,
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppConstants.slate400,
                          ),
                          tooltip: 'Dismiss alert',
                          onPressed: _dismissWithAnimation,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
