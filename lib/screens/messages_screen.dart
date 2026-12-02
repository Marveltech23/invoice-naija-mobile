import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/constants.dart';
import '../models/admin_message.dart';
import '../models/user_profile.dart';
import '../services/admin_messages_service.dart';
import '../services/local_cache_service.dart';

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
        fg: Color(0xFF047857),
        bg: Color(0xFFECFDF5),
        border: Color(0xFFA7F3D0),
        icon: Icons.auto_awesome_rounded,
      );
    case 'promo':
      return const AdminMessageCategoryVisual(
        fg: Color(0xFF7E22CE),
        bg: Color(0xFFFAF5FF),
        border: Color(0xFFE9D5FF),
        icon: Icons.local_offer_rounded,
      );
    case 'maintenance':
      return const AdminMessageCategoryVisual(
        fg: Color(0xFFB45309),
        bg: Color(0xFFFFFBEB),
        border: Color(0xFFFDE68A),
        icon: Icons.build_rounded,
      );
    case 'urgent':
      return const AdminMessageCategoryVisual(
        fg: Color(0xFFB91C1C),
        bg: Color(0xFFFEF2F2),
        border: Color(0xFFFECACA),
        icon: Icons.warning_amber_rounded,
      );
    case 'announcement':
    default:
      return const AdminMessageCategoryVisual(
        fg: Color(0xFF1D4ED8),
        bg: Color(0xFFEFF6FF),
        border: Color(0xFFBFDBFE),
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
    await AppConstants.launchWebPricing();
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
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                      color: AppConstants.slate300,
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
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: visual.bg,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: visual.border),
                                ),
                                child: Text(
                                  message.categoryLabel,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: visual.fg,
                                  ),
                                ),
                              ),
                              if (message.isDirectMessage)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppConstants.slate100,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    'Direct to you',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppConstants.slate700,
                                    ),
                                  ),
                                ),
                              Text(
                                formatAdminMessageTime(message.createdAt),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  color: AppConstants.slate500,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            message.title,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppConstants.slate900,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppConstants.slate500),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Divider(height: 1, color: AppConstants.slate200),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          message.body,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            color: AppConstants.slate700,
                            height: 1.6,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'From InvoiceNaija Team · ${AppConstants.formatDate(message.createdAt)}',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: AppConstants.slate400,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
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
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: Text(
                            message.ctaLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppConstants.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      flex: message.ctaLabel != null && message.ctaUrl != null ? 0 : 1,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppConstants.slate700,
                          side: const BorderSide(color: AppConstants.slate300),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 13,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          'Close',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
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
  String _filter = 'all'; // 'all' | 'unread'
  bool _didAutoOpenInitial = false;

  @override
  void initState() {
    super.initState();
    _messages = LocalCacheService.getCachedAdminMessages();
    _isLoading = _messages.isEmpty;

    _loadMessages(forceRefresh: widget.initialMessageId != null);

    if (widget.initialMessageId != null && _messages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tryAutoOpenInitialMessage();
      });
    }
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
      backgroundColor: AppConstants.slate50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Messages & Updates',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 17,
            color: AppConstants.slate900,
          ),
        ),
        actions: [
          if (_unreadCount > 0)
            TextButton.icon(
              onPressed: _markAllRead,
              icon: const Icon(Icons.done_all_rounded, size: 16),
              label: Text(
                'Mark read',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: TextButton.styleFrom(
                foregroundColor: AppConstants.primaryDark,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppConstants.slate700),
            tooltip: 'Refresh messages',
            onPressed: () => _loadMessages(forceRefresh: true),
          ),
        ],
      ),
      body: Column(
        children: [
          // Filter Strip
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                _buildFilterPill(
                  label: 'All (${_messages.length})',
                  active: _filter == 'all',
                  onTap: () => setState(() => _filter = 'all'),
                ),
                const SizedBox(width: 8),
                _buildFilterPill(
                  label: 'Unread ($_unreadCount)',
                  active: _filter == 'unread',
                  onTap: () => setState(() => _filter = 'unread'),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppConstants.slate200),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _loadMessages(forceRefresh: true),
              color: AppConstants.primary,
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(color: AppConstants.primary),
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
                                  color: AppConstants.primaryLight,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Icon(
                                  Icons.mark_email_read_outlined,
                                  size: 32,
                                  color: AppConstants.primaryDark,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              _filter == 'unread'
                                  ? 'No unread messages'
                                  : 'No announcements yet',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppConstants.slate900,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _filter == 'unread'
                                  ? 'You have read all updates from InvoiceNaija.'
                                  : 'Product updates, offers, and important alerts from the InvoiceNaija team will appear here.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                color: AppConstants.slate500,
                                height: 1.45,
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? AppConstants.slate900 : AppConstants.slate100,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppConstants.slate600,
          ),
        ),
      ),
    );
  }

  Widget _buildMessageCard(AdminMessage msg) {
    final visual = adminMessageVisualFor(msg.category);
    final isUnread = !msg.isRead;

    return Material(
      color: isUnread ? const Color(0xFFF0FDF4) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => _openMessage(msg),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isUnread ? const Color(0xFF86EFAC) : AppConstants.slate200,
              width: isUnread ? 1.2 : 1,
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
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: visual.bg,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: visual.border),
                                ),
                                child: Text(
                                  msg.categoryLabel,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: visual.fg,
                                  ),
                                ),
                              ),
                              if (msg.isDirectMessage)
                                Text(
                                  'Direct',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppConstants.slate500,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          formatAdminMessageTime(msg.createdAt),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: AppConstants.slate400,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (isUnread) ...[
                          const SizedBox(width: 6),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppConstants.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      msg.title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: isUnread ? FontWeight.w800 : FontWeight.w700,
                        color: AppConstants.slate900,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      msg.body,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        color: AppConstants.slate600,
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
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.primaryDark,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 13,
                            color: AppConstants.primaryDark,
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
