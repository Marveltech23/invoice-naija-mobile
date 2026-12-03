import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/constants.dart';
import '../core/theme.dart';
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
                color: AppColors.transparent,
                child: InkWell(
                  onTap: () {
                    _autoDismissTimer?.cancel();
                    widget.onTapRead(msg);
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                    decoration: BoxDecoration(
                      color: AppColors.ink,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isUrgent ? AppColors.danger : AppColors.inkBorder,
                        width: 1,
                      ),
                      boxShadow: AppTheme.softShadow,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: AppColors.inkSoft,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.inkBorder),
                          ),
                          child: Icon(
                            visual.icon,
                            size: 20,
                            color: isUrgent ? AppColors.dangerBorder : AppColors.primaryLight,
                          ),
                        ),
                        const SizedBox(width: 12),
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
                                      style: GoogleFonts.figtree(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primaryLight,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'now',
                                    style: GoogleFonts.figtree(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.inkMutedText,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                msg.title,
                                style: GoogleFonts.figtree(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                msg.body,
                                style: GoogleFonts.figtree(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.inkMutedText,
                                  height: 1.35,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Tap to read message',
                                style: GoogleFonts.figtree(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryTintBorder,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: EdgeInsets.zero,
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.inkMutedText,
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
