class AdminMessage {
  final String id;
  final String title;
  final String body;
  final String category; // announcement | feature | promo | maintenance | urgent
  final String targetPlatform; // all | web | mobile
  final String targetAudience; // all | free | paid | user
  final String? targetUserId;
  final String? ctaLabel;
  final String? ctaUrl;
  final bool isActive;
  final DateTime? expiresAt;
  final DateTime createdAt;
  final bool isRead;

  const AdminMessage({
    required this.id,
    required this.title,
    required this.body,
    this.category = 'announcement',
    this.targetPlatform = 'all',
    this.targetAudience = 'all',
    this.targetUserId,
    this.ctaLabel,
    this.ctaUrl,
    this.isActive = true,
    this.expiresAt,
    required this.createdAt,
    this.isRead = false,
  });

  bool get isDirectMessage => targetAudience == 'user';

  bool isExpiredAt(DateTime now) =>
      expiresAt != null && !expiresAt!.isAfter(now);

  String get categoryLabel {
    switch (category.toLowerCase()) {
      case 'feature':
        return 'New Feature';
      case 'promo':
        return 'Offer';
      case 'maintenance':
        return 'Maintenance';
      case 'urgent':
        return 'Urgent Alert';
      case 'announcement':
      default:
        return 'Announcement';
    }
  }

  AdminMessage copyWith({
    bool? isRead,
  }) {
    return AdminMessage(
      id: id,
      title: title,
      body: body,
      category: category,
      targetPlatform: targetPlatform,
      targetAudience: targetAudience,
      targetUserId: targetUserId,
      ctaLabel: ctaLabel,
      ctaUrl: ctaUrl,
      isActive: isActive,
      expiresAt: expiresAt,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
    );
  }

  factory AdminMessage.fromMap(
    Map<String, dynamic> map, {
    bool? isReadOverride,
  }) {
    final rawCreated = map['created_at']?.toString();
    final rawExpires = map['expires_at']?.toString();
    final parsedCreated = rawCreated != null ? DateTime.tryParse(rawCreated) : null;
    final parsedExpires = rawExpires != null && rawExpires.isNotEmpty
        ? DateTime.tryParse(rawExpires)
        : null;

    final rawCtaLabel = map['cta_label']?.toString().trim();
    final rawCtaUrl = map['cta_url']?.toString().trim();
    final rawTargetUser = map['target_user_id']?.toString().trim();

    return AdminMessage(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      body: (map['body'] ?? '').toString(),
      category: (map['category'] ?? 'announcement').toString().toLowerCase(),
      targetPlatform: (map['target_platform'] ?? 'all').toString().toLowerCase(),
      targetAudience: (map['target_audience'] ?? 'all').toString().toLowerCase(),
      targetUserId: (rawTargetUser != null && rawTargetUser.isNotEmpty) ? rawTargetUser : null,
      ctaLabel: (rawCtaLabel != null && rawCtaLabel.isNotEmpty) ? rawCtaLabel : null,
      ctaUrl: (rawCtaUrl != null && rawCtaUrl.isNotEmpty) ? rawCtaUrl : null,
      isActive: map['is_active'] != false,
      expiresAt: parsedExpires,
      createdAt: parsedCreated ?? DateTime.now(),
      isRead: isReadOverride ?? (map['is_read'] == true),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'body': body,
      'category': category,
      'target_platform': targetPlatform,
      'target_audience': targetAudience,
      'target_user_id': targetUserId,
      'cta_label': ctaLabel,
      'cta_url': ctaUrl,
      'is_active': isActive,
      'expires_at': expiresAt?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'is_read': isRead,
    };
  }
}
