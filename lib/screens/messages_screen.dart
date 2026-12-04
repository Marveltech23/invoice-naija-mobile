import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/admin_message.dart';
import '../models/user_profile.dart';
import '../services/admin_messages_service.dart';
import '../services/app_refresh_service.dart';
import '../services/local_cache_service.dart';
import 'pricing_screen.dart';

class AdminMessageCategoryVisual {
  final Color fg;
  final Color bg;
  final Color border;
  final IconData icon;

  const AdminMessageCategoryVisual({
    required this.fg,
    required this.bg,
    required this.border,
    required this.icon,
  });
}

AdminMessageCategoryVisual adminMessageVisualFor(String category) {
  switch (category.toLowerCase()) {
    case 'feature':
      return const AdminMessageCategoryVisual(
        fg: AppColors.primaryDeep,
        bg: AppColors.primaryTint,
        border: AppColors.primaryTintBorder,
        icon: Icons.new_releases_rounded,
      );
    case 'promo':
      return const AdminMessageCategoryVisual(
        fg: AppColors.primaryDeep,
        bg: AppColors.primaryTint,
        border: AppColors.primaryTintBorder,
        icon: Icons.local_offer_rounded,
      );
    case 'maintenance':
      return const AdminMessageCategoryVisual(
        fg: AppColors.warningDark,
        bg: AppColors.warningTint,
        border: AppColors.warningBorder,
        icon: Icons.build_rounded,
      );
    case 'urgent':
      return const AdminMessageCategoryVisual(
        fg: AppColors.dangerDark,
        bg: AppColors.dangerTint,
        border: AppColors.dangerBorder,
        icon: Icons.warning_amber_rounded,
      );
    case 'announcement':
    default:
      return const AdminMessageCategoryVisual(
        fg: AppColors.infoDark,
        bg: AppColors.infoTint,
        border: AppColors.infoBorder,
        icon: Icons.campaign_rounded,
      );
  }
}

String formatAdminMessageTime(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return AppConstants.formatDate(dt);
}

Future<void> _launchMessageCta(BuildContext context, String rawUrl) async {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return;

  if (trimmed == '/pricing' || trimmed.startsWith('/pricing?')) {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const PricingScreen()),
    );
    return;
  }

  final resolved = trimmed.startsWith('/')
      ? '${AppConstants.webBaseUrl}$trimmed'
      : trimmed;

  final uri = Uri.tryParse(resolved);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;

  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open link on this device.')),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open link on this device.')),
      );
    }
  }
}

/// Reusable bottom sheet for reading an admin broadcast or direct message in full.
/// Automatically marks the message as read and syncs the read receipt to Supabase.
Future<void> showAdminMessageReaderSheet(
  BuildContext context,
  AdminMessage message, {
  VoidCallback? onMarkedRead,
}) async {
  if (!message.isRead) {
    await AdminMessagesService.markAsRead(message.id);
    onMarkedRead?.call();
  }

  if (!context.mounted) return;
  final visual = adminMessageVisualFor(message.category);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) {
      final maxHeight = MediaQuery.of(sheetCtx).size.height * 0.85;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: visual.bg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: visual.border),
                      ),
                      child: Icon(visual.icon, color: visual.fg, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: AppTheme.statusChip(
                                  background: visual.bg,
                                  borderColor: visual.border,
                                ),
                                child: Text(
                                  message.categoryLabel,
                                  style: GoogleFonts.figtree(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: visual.fg,
                                  ),
                                ),
                              ),
                              if (message.isDirectMessage)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 3,
                                  ),
                                  decoration: AppTheme.statusChip(
                                    background: AppColors.surfaceMuted,
                                  ),
                                  child: Text(
                                    'Direct to you',
                                    style: GoogleFonts.figtree(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.inkSoft,
                                    ),
                                  ),
                                ),
                              Text(
                                formatAdminMessageTime(message.createdAt),
                                style: GoogleFonts.figtree(
                                  fontSize: 12,
                                  color: AppColors.muted,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            message.title,
                            style: GoogleFonts.figtree(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          message.body,
                          style: GoogleFonts.figtree(
                            fontSize: 15,
                            color: AppColors.inkSoft,
                            height: 1.55,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'From InvoiceNaija · ${AppConstants.formatDate(message.createdAt)}',
                          style: GoogleFonts.figtree(
                            fontSize: 12,
                            color: AppColors.muted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    if (message.ctaLabel != null &&
                        message.ctaUrl != null) ...[
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            Navigator.of(sheetCtx).pop();
                            await _launchMessageCta(context, message.ctaUrl!);
                          },
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: Text(
                            message.ctaLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      flex: message.ctaLabel != null && message.ctaUrl != null ? 0 : 1,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                        child: const Text('Close'),
                      ),
                    ),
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

class MessagesScreen extends StatefulWidget {
  final String? initialMessageId;
  final UserProfile? profile;

  const MessagesScreen({
    super.key,
    this.initialMessageId,
    this.profile,
  });

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  List<AdminMessage> _messages = [];
  bool _isLoading = true;
  String _filter = 'all';
  bool _didAutoOpenInitial = false;

  @override
  void initState() {
    super.initState();
    AppRefreshService.tabRefreshTick.addListener(_onForegroundRefresh);
    _messages = LocalCacheService.getCachedAdminMessages();
    _isLoading = _messages.isEmpty;

    _loadMessages(forceRefresh: widget.initialMessageId != null);

    if (widget.initialMessageId != null && _messages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tryAutoOpenInitialMessage();
      });
    }
  }

  void _onForegroundRefresh() {
    if (!mounted || AppRefreshService.lastTargetTabIndex != -1) return;
    _loadMessages(forceRefresh: true);
  }

  @override
  void dispose() {
    AppRefreshService.tabRefreshTick.removeListener(_onForegroundRefresh);
    super.dispose();
  }

  Future<void> _loadMessages({bool forceRefresh = false}) async {
    try {
      final list = await AdminMessagesService.getMessages(
        forceRefresh: forceRefresh,
        profile: widget.profile,
      );
      if (!mounted) return;
      setState(() {
        _messages = list;
        _isLoading = false;
      });
      _tryAutoOpenInitialMessage();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  void _tryAutoOpenInitialMessage() {
    if (_didAutoOpenInitial || !mounted) return;
    final targetId = widget.initialMessageId;
    if (targetId == null || targetId.isEmpty) return;

    AdminMessage? match;
    for (final m in _messages) {
      if (m.id == targetId) {
        match = m;
        break;
      }
    }
    if (match != null) {
      _didAutoOpenInitial = true;
      _openMessage(match);
    }
  }

  Future<void> _openMessage(AdminMessage msg) async {
    await showAdminMessageReaderSheet(
      context,
      msg,
      onMarkedRead: () {
        if (!mounted) return;
        setState(() {
          _messages = _messages
              .map((m) => m.id == msg.id ? m.copyWith(isRead: true) : m)
              .toList();
        });
      },
    );
  }

  Future<void> _markAllRead() async {
    final unreadIds = _messages.where((m) => !m.isRead).map((m) => m.id).toList();
    if (unreadIds.isEmpty) return;
    setState(() {
      _messages = _messages.map((m) => m.copyWith(isRead: true)).toList();
    });
    await AdminMessagesService.markAllAsRead(unreadIds);
  }

  int get _unreadCount => _messages.where((m) => !m.isRead).length;

  List<AdminMessage> get _filteredMessages {
    if (_filter == 'unread') {
      return _messages.where((m) => !m.isRead).toList();
    }
    return _messages;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _filteredMessages;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: AppColors.transparent,
        title: Text(
          'Messages',
          style: GoogleFonts.figtree(
            fontWeight: FontWeight.w800,
            fontSize: 20,
            letterSpacing: -0.3,
            color: AppColors.ink,
          ),
        ),
        actions: [
          if (_unreadCount > 0)
            TextButton.icon(
              onPressed: _markAllRead,
              icon: const Icon(Icons.done_all_rounded, size: 16),
              label: Text(
                'Mark read',
                style: GoogleFonts.figtree(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primaryDeep,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildFilterPill(
                  label: 'All (${_messages.length})',
                  active: _filter == 'all',
                  onTap: () => setState(() => _filter = 'all'),
                ),
                _buildFilterPill(
                  label: 'Unread ($_unreadCount)',
                  active: _filter == 'unread',
                  onTap: () => setState(() => _filter = 'unread'),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _loadMessages(forceRefresh: true),
              color: AppColors.primary,
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(color: AppColors.primary),
                    )
                  : visible.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(32),
                          children: [
                            const SizedBox(height: 48),
                            Center(
                              child: Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: AppColors.primaryTint,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: const Icon(
                                  Icons.mark_email_read_rounded,
                                  size: 32,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              _filter == 'unread'
                                  ? 'No unread messages'
                                  : 'No messages yet',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.figtree(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _filter == 'unread'
                                  ? 'You have read all messages.'
                                  : 'Updates and account alerts from InvoiceNaija will appear here.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.figtree(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: AppColors.muted,
                                height: 1.45,
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(20),
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (_, index) => _buildMessageCard(visible[index]),
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPill({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppColors.ink : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: GoogleFonts.figtree(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: active ? AppColors.white : AppColors.muted,
          ),
        ),
      ),
    );
  }

  Widget _buildMessageCard(AdminMessage msg) {
    final visual = adminMessageVisualFor(msg.category);
    final isUnread = !msg.isRead;

    return Material(
      color: isUnread ? AppColors.primaryTint : AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => _openMessage(msg),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isUnread ? AppColors.primaryTintBorder : AppColors.border,
              width: 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: visual.bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: visual.border),
                ),
                child: Icon(visual.icon, size: 20, color: visual.fg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: AppTheme.statusChip(
                                  background: visual.bg,
                                  borderColor: visual.border,
                                ),
                                child: Text(
                                  msg.categoryLabel,
                                  style: GoogleFonts.figtree(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: visual.fg,
                                  ),
                                ),
                              ),
                              if (msg.isDirectMessage)
                                Text(
                                  'Direct',
                                  style: GoogleFonts.figtree(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.muted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          formatAdminMessageTime(msg.createdAt),
                          style: GoogleFonts.figtree(
                            fontSize: 12,
                            color: AppColors.muted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (isUnread) ...[
                          const SizedBox(width: 6),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      msg.title,
                      style: GoogleFonts.figtree(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      msg.body,
                      style: GoogleFonts.figtree(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                        height: 1.4,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (msg.ctaLabel != null && msg.ctaUrl != null) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              msg.ctaLabel!,
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryDeep,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 14,
                            color: AppColors.primaryDeep,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
