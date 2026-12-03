import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
import '../widgets/cached_business_logo.dart';
import '../widgets/network_error_dialog.dart';

class TeamWorkspaceScreen extends StatefulWidget {
  const TeamWorkspaceScreen({super.key});

  @override
  State<TeamWorkspaceScreen> createState() => _TeamWorkspaceScreenState();
}

class _TeamWorkspaceScreenState extends State<TeamWorkspaceScreen> {
  WorkspaceSummary? _activeWorkspace;
  List<WorkspaceSummary> _allWorkspaces = [];
  List<WorkspaceMember> _members = [];
  List<WorkspaceInvitation> _invitations = [];
  List<WorkspaceActivity> _activities = [];
  Map<String, StaffPerformanceStat> _staffStats = {};
  WorkspaceSubscriptionInfo? _subInfo;
  int _activeTab = 0; // 0: Team & Seats, 1: Staff Activity
  String _activityMemberFilter = 'all';
  String _activityTypeFilter = 'all';
  bool _loading = true;
  bool _switching = false;
  bool _didSwitchWorkspace = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      await WorkspaceService.autoAcceptPendingInvites();
      final results = await Future.wait([
        WorkspaceService.getActiveWorkspace(),
        WorkspaceService.getUserWorkspaces(),
      ]);

      final active = results[0] as WorkspaceSummary?;
      final all = results[1] as List<WorkspaceSummary>;

      List<WorkspaceMember> members = [];
      List<WorkspaceInvitation> invites = [];
      List<WorkspaceActivity> activities = [];
      Map<String, StaffPerformanceStat> staffStats = {};
      WorkspaceSubscriptionInfo? sub;

      if (active != null && active.id.isNotEmpty) {
        final detailResults = await Future.wait([
          WorkspaceService.getWorkspaceMembers(active.id),
          WorkspaceService.getWorkspaceInvitations(active.id),
          WorkspaceService.getWorkspaceSubscriptionInfo(active.id),
          WorkspaceService.getWorkspaceActivities(active.id, limit: 80),
          WorkspaceService.getStaffPerformanceStats(active.id),
        ]);
        members = detailResults[0] as List<WorkspaceMember>;
        invites = detailResults[1] as List<WorkspaceInvitation>;
        sub = detailResults[2] as WorkspaceSubscriptionInfo;
        activities = detailResults[3] as List<WorkspaceActivity>;
        staffStats = detailResults[4] as Map<String, StaffPerformanceStat>;
      }

      if (mounted) {
        setState(() {
          _activeWorkspace = active;
          _allWorkspaces = all;
          _members = members;
          _invitations = invites;
          _activities = activities;
          _staffStats = staffStats;
          _subInfo = sub;
          _loading = false;
        });
      }
    } catch (e, st) {
      if (mounted) {
        setState(() => _loading = false);
        if (NetworkErrorHelper.isNetworkError(e)) {
          NetworkErrorHelper.showOfflineModal(context, onRetry: _loadAll);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(NetworkErrorHelper.getFriendlyMessage(
                e,
                stackTrace: st,
                context: 'team_workspace_load',
                fallbackMessage: 'Unable to load team workspace right now.',
              )),
              backgroundColor: AppColors.danger,
            ),
          );
        }
      }
    }
  }

  Future<void> _switchWorkspace(WorkspaceSummary target) async {
    if (_activeWorkspace?.id == target.id || _switching) return;
    setState(() => _switching = true);
    try {
      await WorkspaceService.switchWorkspace(target.id);
      _didSwitchWorkspace = true;
      await _loadAll(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Switched workspace to ${target.businessName}'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'switch_workspace',
              fallbackMessage: 'Unable to switch workspace right now.',
            )),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _shareInviteLink(WorkspaceInvitation invite) async {
    final link = invite.inviteLink;
    final bizName = _activeWorkspace?.businessName ?? 'our InvoiceNaija workspace';
    if (link == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invite link is unavailable for this older invite. Revoke and send a new invite.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    final text = '''
Hello! You've been invited to join *$bizName* on InvoiceNaija as *${invite.displayRole}*.

• *On Web:* Tap your invite link:
$link

• *On Mobile App:* Open the InvoiceNaija app and sign up or log in using *${invite.email}* (or tap "Invited to a team?" / "Join with Invite Link" and paste the link above) — your team role activates automatically!
''';

    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: 'Invitation to join $bizName on InvoiceNaija',
      ),
    );
  }

  Future<void> _copyInviteLink(WorkspaceInvitation invite) async {
    final link = invite.inviteLink;
    if (link == null) return;
    await Clipboard.setData(ClipboardData(text: link));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invite link copied to clipboard.'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _openJoinWithLinkSheet() async {
    final linkController = TextEditingController();
    bool submitting = false;
    String? errorMsg;

    final joinedMsg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> submit() async {
            final raw = linkController.text.trim();
            if (raw.isEmpty) {
              setSheetState(() => errorMsg = 'Please paste the team invite link or code.');
              return;
            }
            setSheetState(() {
              submitting = true;
              errorMsg = null;
            });
            try {
              final msg = await WorkspaceService.acceptInvitationByLinkOrToken(raw);
              if (ctx.mounted) Navigator.of(ctx).pop(msg);
            } on WorkspaceValidationException catch (ve) {
              setSheetState(() {
                errorMsg = ve.message;
                submitting = false;
              });
            } catch (e, st) {
              setSheetState(() {
                errorMsg = NetworkErrorHelper.getFriendlyMessage(
                  e,
                  stackTrace: st,
                  context: 'join_workspace_by_link',
                  fallbackMessage: 'Unable to join workspace right now. Please try again.',
                );
                submitting = false;
              });
            }
          }

          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppColors.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Join Team with Invite Link',
                            style: GoogleFonts.figtree(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    Text(
                      'Paste the invite link shared by your business owner to activate your team role on this device.',
                      style: GoogleFonts.figtree(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (errorMsg != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: AppColors.dangerTint,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.dangerBorder),
                        ),
                        child: Text(
                          errorMsg!,
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.dangerDark,
                          ),
                        ),
                      ),
                    ],
                    TextField(
                      controller: linkController,
                      minLines: 1,
                      maxLines: 3,
                      style: GoogleFonts.figtree(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.ink,
                      ),
                      decoration: InputDecoration(
                        hintText: 'https://www.invoicenaijaapp.com/invite/...',
                        prefixIcon: const Icon(Icons.link_rounded, size: 18, color: AppColors.muted),
                        filled: true,
                        fillColor: AppColors.background,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: AppTheme.buttonHeight,
                      child: ElevatedButton.icon(
                        onPressed: submitting ? null : submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: AppColors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                          ),
                        ),
                        icon: submitting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2),
                              )
                            : const Icon(Icons.check_circle_outline_rounded, size: 18),
                        label: Text(
                          submitting ? 'Joining Workspace...' : 'Accept & Join Team',
                          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (joinedMsg != null && mounted) {
      _didSwitchWorkspace = true;
      await _loadAll(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(joinedMsg), backgroundColor: AppColors.primary),
        );
      }
    }
  }

  Future<void> _openInviteSheet() async {
    final ws = _activeWorkspace;
    if (ws == null) return;

    final emailController = TextEditingController();
    String selectedRole = 'sales';
    bool submitting = false;
    String? errorMsg;

    final createdInvite = await showModalBottomSheet<WorkspaceInvitation>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> submit() async {
              final email = emailController.text.trim();
              if (email.isEmpty || !email.contains('@')) {
                setSheetState(() => errorMsg = 'Please enter a valid email address.');
                return;
              }
              setSheetState(() {
                submitting = true;
                errorMsg = null;
              });
              try {
                final inv = await WorkspaceService.createInvitation(
                  businessProfileId: ws.id,
                  email: email,
                  role: selectedRole,
                );
                if (ctx.mounted) Navigator.of(ctx).pop(inv);
              } on WorkspaceValidationException catch (ve) {
                setSheetState(() {
                  errorMsg = ve.message;
                  submitting = false;
                });
              } catch (e, st) {
                setSheetState(() {
                  errorMsg = NetworkErrorHelper.getFriendlyMessage(
                    e,
                    stackTrace: st,
                    context: 'create_team_invitation',
                    fallbackMessage: 'Unable to send invitation right now. Please try again.',
                  );
                  submitting = false;
                });
              }
            }

            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.88,
                ),
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 20,
                    right: 20,
                    top: 16,
                    bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: AppColors.border,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Invite Team Member',
                                style: GoogleFonts.figtree(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                              onPressed: () => Navigator.of(ctx).pop(),
                            ),
                          ],
                        ),
                        Text(
                          'Invite staff to collaborate inside ${ws.businessName}.',
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 16),

                        if (errorMsg != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: AppColors.dangerTint,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.dangerBorder),
                            ),
                            child: Text(
                              errorMsg!,
                              style: GoogleFonts.figtree(
                                fontSize: 13,
                                color: AppColors.dangerDark,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],

                        Text(
                          'Staff Email Address',
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: emailController,
                          keyboardType: TextInputType.emailAddress,
                          style: GoogleFonts.figtree(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: AppColors.ink,
                          ),
                          decoration: InputDecoration(
                            hintText: 'staff@company.ng',
                            prefixIcon: const Icon(Icons.mail_outline_rounded, size: 18, color: AppColors.muted),
                            filled: true,
                            fillColor: AppColors.background,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: AppColors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: AppColors.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),
                        Text(
                          'Assign Role',
                          style: GoogleFonts.figtree(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 8),

                        ...TeamPermissions.assignableRoles.map((roleInfo) {
                          final isSelected = selectedRole == roleInfo.key;
                          return GestureDetector(
                            onTap: () => setSheetState(() => selectedRole = roleInfo.key),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isSelected ? AppColors.primaryTint : AppColors.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected ? AppColors.primary : AppColors.border,
                                  width: isSelected ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    isSelected
                                        ? Icons.radio_button_checked_rounded
                                        : Icons.radio_button_off_rounded,
                                    size: 18,
                                    color: isSelected ? AppColors.primary : AppColors.mutedLight,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          roleInfo.label,
                                          style: GoogleFonts.figtree(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          roleInfo.description,
                                          style: GoogleFonts.figtree(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),

                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: AppTheme.buttonHeight,
                          child: ElevatedButton.icon(
                            onPressed: submitting ? null : submit,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                              ),
                              elevation: 0,
                            ),
                            icon: submitting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(color: AppColors.white, strokeWidth: 2),
                                  )
                                : const Icon(Icons.person_add_alt_1_rounded, size: 18),
                            label: Text(
                              submitting ? 'Creating Invitation...' : 'Create Invitation Link',
                              style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    emailController.dispose();

    if (createdInvite != null && mounted) {
      await _loadAll(silent: true);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.cardRadius)),
          title: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Invitation Ready',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 17, color: AppColors.ink),
                ),
              ),
            ],
          ),
          content: Text(
            'Invitation created for ${createdInvite.email} (${createdInvite.displayRole}). Share the invite link so they can join ${ws.businessName}.',
            style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.muted),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _copyInviteLink(createdInvite);
              },
              child: Text(
                'Copy Link',
                style: GoogleFonts.figtree(color: AppColors.ink, fontWeight: FontWeight.w700),
              ),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                _shareInviteLink(createdInvite);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(Icons.share_rounded, size: 16),
              label: Text('Share Link', style: GoogleFonts.figtree(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _changeMemberRole(WorkspaceMember member) async {
    String selectedRole = TeamPermissions.assignableRoles.any((r) => r.key == member.role)
        ? member.role
        : 'staff';

    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) => SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.85,
              ),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppColors.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Change Staff Role',
                                style: GoogleFonts.figtree(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                member.email.isNotEmpty
                                    ? '${member.name} · ${member.email}'
                                    : member.name,
                                style: GoogleFonts.figtree(
                                  fontSize: 13,
                                  color: AppColors.muted,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...TeamPermissions.assignableRoles.map((r) {
                      final isSelected = selectedRole == r.key;
                      return InkWell(
                        onTap: () => setSheetState(() => selectedRole = r.key),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isSelected ? AppColors.primaryTint : AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected ? AppColors.primary : AppColors.border,
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                isSelected
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 18,
                                color: isSelected ? AppColors.primary : AppColors.mutedLight,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.label,
                                      style: GoogleFonts.figtree(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      r.description,
                                      style: GoogleFonts.figtree(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: AppTheme.buttonHeight,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(ctx).pop(selectedRole),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: AppColors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                          ),
                        ),
                        child: Text(
                          'Update Role',
                          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    if (picked == null || picked == member.role) return;

    try {
      await WorkspaceService.updateMemberRole(member.id, picked);
      await _loadAll(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Updated ${member.name} to ${TeamPermissions.getDisplayRole(picked)}.'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'update_member_role',
              fallbackMessage: 'Unable to update member role right now.',
            )),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _confirmRemoveMember(WorkspaceMember member) async {
    final ws = _activeWorkspace;
    if (ws == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.cardRadius)),
        title: Text(
          'Remove Team Member?',
          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        content: Text(
          'Remove ${member.name} (${member.email}) from ${ws.businessName}? Their invoices, quotations, customers, and expenses will be transferred to the business owner.',
          style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: GoogleFonts.figtree(color: AppColors.muted, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.white,
              minimumSize: const Size(0, 44),
            ),
            child: Text('Remove', style: GoogleFonts.figtree(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final ownerId = ws.ownerUserId ?? SupabaseService.currentUser?.id ?? '';
      await WorkspaceService.removeMember(
        businessProfileId: ws.id,
        member: member,
        ownerId: ownerId,
      );
      await _loadAll(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Removed ${member.name} from workspace.'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'remove_team_member',
              fallbackMessage: 'Unable to remove team member right now.',
            )),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _revokeInvitation(WorkspaceInvitation invite) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.cardRadius)),
        title: Text(
          'Revoke Invitation?',
          style: GoogleFonts.figtree(fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        content: Text(
          'Cancel the pending invitation for ${invite.email}? Their invite link will stop working immediately.',
          style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Keep', style: GoogleFonts.figtree(color: AppColors.muted, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.white,
              minimumSize: const Size(0, 44),
            ),
            child: Text('Revoke', style: GoogleFonts.figtree(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await WorkspaceService.cancelInvitation(invite.id);
      await _loadAll(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Invitation revoked.'),
            backgroundColor: AppColors.ink,
          ),
        );
      }
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(NetworkErrorHelper.getFriendlyMessage(
              e,
              stackTrace: st,
              context: 'revoke_invitation',
              fallbackMessage: 'Unable to revoke invitation right now.',
            )),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Color _roleBadgeBg(String role) {
    return role.toLowerCase() == 'owner' ? AppColors.primaryTint : AppColors.surfaceMuted;
  }

  Color _roleBadgeText(String role) {
    return role.toLowerCase() == 'owner' ? AppColors.primaryDeep : AppColors.ink;
  }

  @override
  Widget build(BuildContext context) {
    final ws = _activeWorkspace;
    final canManageTeam = ws?.canManageTeam ?? false;
    final canInvite = canManageTeam && (_subInfo?.canInviteStaff ?? false);
    final activeStaffCount = _members.where((m) => m.role != 'owner' && m.status == 'active').length;
    final usedSeats = activeStaffCount + _invitations.length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_didSwitchWorkspace);
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
            onPressed: () => Navigator.of(context).pop(_didSwitchWorkspace),
          ),
          title: Text(
            'Team Workspace',
            style: GoogleFonts.figtree(
              fontWeight: FontWeight.w800,
              fontSize: 20,
              letterSpacing: -0.3,
              color: AppColors.ink,
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.link_rounded, color: AppColors.primaryDeep),
              tooltip: 'Join with Invite Link',
              onPressed: _openJoinWithLinkSheet,
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded, color: AppColors.muted),
              tooltip: 'Refresh Team',
              onPressed: _loadAll,
            ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, color: AppColors.border),
          ),
        ),
        floatingActionButton: canInvite
            ? FloatingActionButton.extended(
                onPressed: _openInviteSheet,
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                elevation: 1,
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: Text(
                  'Invite Staff',
                  style: GoogleFonts.figtree(fontWeight: FontWeight.w700),
                ),
              )
            : null,
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
            : RefreshIndicator(
                color: AppColors.primary,
                onRefresh: _loadAll,
                child: ws == null
                    ? ListView(
                        padding: const EdgeInsets.all(AppTheme.screenPadding),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: AppTheme.flatCard(),
                            child: Column(
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryTint,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: const Icon(Icons.groups_rounded, size: 28, color: AppColors.primary),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'No Business Workspace Yet',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.figtree(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Complete your Business Profile in Settings to create your workspace, or paste a team invite link to join an existing company.',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.figtree(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.muted,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                SizedBox(
                                  width: double.infinity,
                                  height: AppTheme.buttonHeight,
                                  child: ElevatedButton.icon(
                                    onPressed: _openJoinWithLinkSheet,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: AppColors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                                      ),
                                    ),
                                    icon: const Icon(Icons.link_rounded, size: 18),
                                    label: Text(
                                      'Join a Team with Invite Link',
                                      style: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 15),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                          AppTheme.screenPadding,
                          16,
                          AppTheme.screenPadding,
                          96,
                        ),
                        children: [
                          // 1. Active Workspace Card (flat ink surface)
                          _buildActiveWorkspaceCard(ws, usedSeats),
                          const SizedBox(height: AppTheme.cardGap),

                          // 2. Team & Seats vs Staff Activity Tab Switcher (Owners, Admins & Managers)
                          if (canManageTeam) ...[
                            _buildWorkspaceTabBar(),
                            const SizedBox(height: 16),
                          ],

                          if (!canManageTeam || _activeTab == 0) ...[
                            // Workspace Switcher (if multiple workspaces)
                            if (_allWorkspaces.length > 1) ...[
                              _buildWorkspaceSwitcher(ws),
                              const SizedBox(height: AppTheme.cardGap),
                            ],

                            // Business Plan / Seat Usage Banner
                            if (canManageTeam) ...[
                              _buildSeatStatusCard(usedSeats),
                              const SizedBox(height: 16),
                            ],

                            // Active Team Members Section (with per-staff sales metrics & drilldown)
                            _buildSectionHeader(
                              'Active Team Members',
                              '${_members.length + (ws.isOwner && !_members.any((m) => m.isOwner) ? 1 : 0)} total',
                            ),
                            const SizedBox(height: 10),
                            _buildMembersList(ws, canManageTeam),

                            const SizedBox(height: 20),

                            // Pending Invitations Section
                            if (canManageTeam || _invitations.isNotEmpty) ...[
                              _buildSectionHeader(
                                'Pending Invitations',
                                '${_invitations.length} pending',
                              ),
                              const SizedBox(height: 10),
                              _buildInvitationsList(canManageTeam),
                            ],
                          ] else ...[
                            // Staff Activity Feed & Filter Controls (1:1 with Web Monitoring)
                            _buildStaffActivitySection(ws),
                          ],
                        ],
                      ),
              ),
      ),
    );
  }

  Widget _buildActiveWorkspaceCard(WorkspaceSummary ws, int usedSeats) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: AppColors.inkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.inkSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.inkBorder),
                ),
                child: ws.logoUrl != null && ws.logoUrl!.isNotEmpty
                    ? CachedBusinessLogo(
                        url: ws.logoUrl!,
                        width: 48,
                        height: 48,
                        borderRadius: BorderRadius.circular(12),
                        fallback: const Icon(Icons.business_rounded, color: AppColors.white, size: 24),
                      )
                    : const Icon(Icons.business_rounded, color: AppColors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ACTIVE WORKSPACE',
                      style: GoogleFonts.figtree(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppColors.primaryLight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ws.businessName,
                      style: GoogleFonts.figtree(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: AppColors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: AppTheme.statusChip(background: AppColors.inkSoft),
                child: Text(
                  'Role: ${ws.displayRole}',
                  style: GoogleFonts.figtree(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.white,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: AppTheme.statusChip(
                  background: AppColors.primaryTint,
                ),
                child: Text(
                  '$usedSeats / ${TeamPermissions.maxStaffSeats} seats used',
                  style: GoogleFonts.figtree(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDeep,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspaceSwitcher(WorkspaceSummary active) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.swap_horiz_rounded, color: AppColors.primary, size: 18),
              const SizedBox(width: 8),
              Text(
                'Switch Workspace (${_allWorkspaces.length})',
                style: GoogleFonts.figtree(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ..._allWorkspaces.map((w) {
            final isCurrent = w.id == active.id;
            return InkWell(
              onTap: _switching ? null : () => _switchWorkspace(w),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isCurrent ? AppColors.primaryTint : AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isCurrent ? AppColors.primary : AppColors.border,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isCurrent ? Icons.check_circle_rounded : Icons.business_rounded,
                      size: 18,
                      color: isCurrent ? AppColors.primary : AppColors.muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            w.businessName,
                            style: GoogleFonts.figtree(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          Text(
                            w.displayRole,
                            style: GoogleFonts.figtree(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isCurrent)
                      Text(
                        'ACTIVE',
                        style: GoogleFonts.figtree(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDeep,
                        ),
                      )
                    else
                      Text(
                        'Switch',
                        style: GoogleFonts.figtree(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDeep,
                        ),
                      ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildSeatStatusCard(int usedSeats) {
    final canInvite = _subInfo?.canInviteStaff ?? false;

    return Container(
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: BoxDecoration(
        color: canInvite ? AppColors.primaryTint : AppColors.warningTint,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(
          color: canInvite ? AppColors.primaryTintBorder : AppColors.warningBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                canInvite ? Icons.verified_user_rounded : Icons.workspace_premium_rounded,
                size: 20,
                color: canInvite ? AppColors.primaryDeep : AppColors.warningDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  canInvite ? (_subInfo?.planName ?? 'Business Workspace Active') : 'Team Seats Locked',
                  style: GoogleFonts.figtree(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: canInvite ? AppColors.primaryDeep : AppColors.warningDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            canInvite
                ? 'Using $usedSeats of ${TeamPermissions.maxStaffSeats} available staff seats. Invited members share your company branding and invoicing workspace.'
                : 'Upgrade to Business Workspace (₦5,000/mo or ₦50,000/yr) on web to invite up to 5 staff members with role-based permissions.',
            style: GoogleFonts.figtree(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: canInvite ? AppColors.primaryDeep : AppColors.warningDark,
              height: 1.4,
            ),
          ),
          if (!canInvite) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                onPressed: () => AppConstants.launchWebPricing(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                  ),
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(
                  'Upgrade on Web',
                  style: GoogleFonts.figtree(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, String subtitle) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.figtree(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          subtitle,
          style: GoogleFonts.figtree(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.muted,
          ),
        ),
      ],
    );
  }

  Widget _buildWorkspaceTabBar() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: AppTheme.flatCard(radius: 14),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _activeTab = 0),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                decoration: BoxDecoration(
                  color: _activeTab == 0 ? AppColors.ink : AppColors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.groups_rounded,
                      size: 16,
                      color: _activeTab == 0 ? AppColors.white : AppColors.muted,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Team & Seats',
                        style: GoogleFonts.figtree(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: _activeTab == 0 ? AppColors.white : AppColors.muted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _activeTab = 1),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                decoration: BoxDecoration(
                  color: _activeTab == 1 ? AppColors.ink : AppColors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 16,
                      color: _activeTab == 1 ? AppColors.white : AppColors.muted,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Staff Activity (${_activities.length})',
                        style: GoogleFonts.figtree(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: _activeTab == 1 ? AppColors.white : AppColors.muted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaffActivitySection(WorkspaceSummary ws) {
    final currentUserEmail = SupabaseService.currentUser?.email ?? '';
    final hasOwnerRow = _members.any((m) => m.isOwner);
    final memberChoices = <WorkspaceMember>[
      if (ws.isOwner && !hasOwnerRow)
        WorkspaceMember(
          id: 'owner-self',
          userId: SupabaseService.currentUser?.id,
          businessProfileId: ws.id,
          role: 'owner',
          displayRole: 'Owner',
          email: currentUserEmail,
          name: TeamPermissions.formatNameFromEmail(currentUserEmail),
          status: 'active',
          isOwner: true,
        ),
      ..._members.where((m) => m.userId != null && m.userId!.isNotEmpty),
    ];

    final filtered = _activities.where((a) {
      if (_activityMemberFilter != 'all' && a.userId != _activityMemberFilter) {
        return false;
      }
      if (_activityTypeFilter != 'all' && a.entityType.toLowerCase() != _activityTypeFilter) {
        return false;
      }
      return true;
    }).toList();

    const typeFilters = <Map<String, String>>[
      {'id': 'all', 'label': 'All Actions'},
      {'id': 'invoice', 'label': 'Invoices'},
      {'id': 'quotation', 'label': 'Quotes'},
      {'id': 'payment', 'label': 'Payments'},
      {'id': 'customer', 'label': 'Clients'},
      {'id': 'expense', 'label': 'Expenses'},
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Staff Activity Monitor', '${filtered.length} logs'),
        const SizedBox(height: 6),
        Text(
          'Invoices, quotes, payments, clients, and expenses logged by your team across web and mobile.',
          style: GoogleFonts.figtree(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 12),

        // Member Filter Strip
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All Staff'),
                  selected: _activityMemberFilter == 'all',
                  onSelected: (_) => setState(() => _activityMemberFilter = 'all'),
                  backgroundColor: AppColors.surface,
                  selectedColor: AppColors.ink,
                  side: const BorderSide(color: AppColors.border),
                  labelStyle: GoogleFonts.figtree(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _activityMemberFilter == 'all' ? AppColors.white : AppColors.ink,
                  ),
                ),
              ),
              ...memberChoices.map((m) {
                final uid = m.userId ?? '';
                final selected = _activityMemberFilter == uid;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(m.name),
                    selected: selected,
                    onSelected: (_) => setState(() => _activityMemberFilter = uid),
                    backgroundColor: AppColors.surface,
                    selectedColor: AppColors.primary,
                    side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
                    labelStyle: GoogleFonts.figtree(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: selected ? AppColors.white : AppColors.ink,
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Entity Type Filter Strip
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: typeFilters.map((f) {
              final selected = _activityTypeFilter == f['id'];
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  label: Text(f['label']!),
                  selected: selected,
                  onSelected: (_) => setState(() => _activityTypeFilter = f['id']!),
                  backgroundColor: AppColors.surface,
                  selectedColor: AppColors.primaryTint,
                  checkmarkColor: AppColors.primaryDeep,
                  labelStyle: GoogleFonts.figtree(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppColors.primaryDeep : AppColors.muted,
                  ),
                  side: BorderSide(
                    color: selected ? AppColors.primaryTintBorder : AppColors.border,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 14),

        if (filtered.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: AppTheme.flatCard(),
            child: Column(
              children: [
                const Icon(Icons.history_toggle_off_rounded, size: 36, color: AppColors.mutedLight),
                const SizedBox(height: 10),
                Text(
                  'No staff activity yet.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.figtree(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Invoices, quotes, payments, and expenses logged by your team will appear here.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.figtree(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          )
        else
          ...filtered.map(_buildActivityTile),
      ],
    );
  }

  Widget _buildActivityTile(WorkspaceActivity activity) {
    final IconData icon;
    final bool isPayment = activity.entityType.toLowerCase() == 'payment';
    switch (activity.entityType.toLowerCase()) {
      case 'invoice':
        icon = Icons.receipt_long_rounded;
        break;
      case 'quotation':
        icon = Icons.request_quote_rounded;
        break;
      case 'payment':
        icon = Icons.check_circle_rounded;
        break;
      case 'expense':
        icon = Icons.account_balance_wallet_rounded;
        break;
      case 'customer':
        icon = Icons.person_add_alt_1_rounded;
        break;
      default:
        icon = Icons.bolt_rounded;
    }

    final Color bg = isPayment ? AppColors.primaryTint : AppColors.surfaceMuted;
    final Color accent = isPayment ? AppColors.primary : AppColors.ink;

    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.cardGap),
      padding: const EdgeInsets.all(AppTheme.cardPadding),
      decoration: AppTheme.flatCard(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activity.summary,
                  style: GoogleFonts.figtree(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: AppTheme.statusChip(background: AppColors.surfaceMuted),
                      child: Text(
                        '${activity.userName} · ${activity.userRole}',
                        style: GoogleFonts.figtree(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    Text(
                      AppConstants.formatDate(activity.createdAt),
                      style: GoogleFonts.figtree(
                        fontSize: 12,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMembersList(WorkspaceSummary ws, bool canManageTeam) {
    final currentUserEmail = SupabaseService.currentUser?.email ?? '';
    final hasOwnerRow = _members.any((m) => m.isOwner);
    final items = <WorkspaceMember>[
      if (ws.isOwner && !hasOwnerRow)
        WorkspaceMember(
          id: 'owner-self',
          userId: SupabaseService.currentUser?.id,
          businessProfileId: ws.id,
          role: 'owner',
          displayRole: 'Owner',
          email: currentUserEmail,
          name: TeamPermissions.formatNameFromEmail(currentUserEmail),
          status: 'active',
          isOwner: true,
        ),
      ..._members,
    ];

    if (items.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: AppTheme.flatCard(),
        child: Text(
          'No active team members yet. Tap Invite Staff to add your team.',
          textAlign: TextAlign.center,
          style: GoogleFonts.figtree(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: AppColors.muted,
          ),
        ),
      );
    }

    return Column(
      children: items.map((member) {
        final isSelf = member.userId != null && member.userId == SupabaseService.currentUser?.id;
        final canModify = canManageTeam && !member.isOwner && !isSelf;

        return Container(
          margin: const EdgeInsets.only(bottom: AppTheme.cardGap),
          padding: const EdgeInsets.all(AppTheme.cardPadding),
          decoration: AppTheme.flatCard(),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: _roleBadgeBg(member.role),
                child: Text(
                  member.name.isNotEmpty ? member.name[0].toUpperCase() : 'T',
                  style: GoogleFonts.figtree(
                    fontWeight: FontWeight.w700,
                    color: _roleBadgeText(member.role),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            member.name,
                            style: GoogleFonts.figtree(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isSelf) ...[
                          const SizedBox(width: 6),
                          Text(
                            '(You)',
                            style: GoogleFonts.figtree(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primaryDeep,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      member.email,
                      style: GoogleFonts.figtree(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: AppTheme.statusChip(
                            background: _roleBadgeBg(member.role),
                            borderColor: member.role.toLowerCase() == 'owner'
                                ? AppColors.primaryTintBorder
                                : AppColors.border,
                          ),
                          child: Text(
                            member.displayRole,
                            style: GoogleFonts.figtree(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _roleBadgeText(member.role),
                            ),
                          ),
                        ),
                        if (canManageTeam && member.userId != null && _staffStats[member.userId!] != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: AppTheme.statusChip(background: AppColors.background),
                            child: Text(
                              '${_staffStats[member.userId!]!.invoiceCount} inv · ${AppConstants.formatNaira(_staffStats[member.userId!]!.totalBilled)}',
                              style: GoogleFonts.figtree(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        if (canManageTeam && member.userId != null && member.userId!.isNotEmpty)
                          InkWell(
                            onTap: () {
                              setState(() {
                                _activityMemberFilter = member.userId!;
                                _activityTypeFilter = 'all';
                                _activeTab = 1;
                              });
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                              child: Text(
                                'View Activity',
                                style: GoogleFonts.figtree(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryDeep,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (canModify)
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_rounded, color: AppColors.muted),
                  onSelected: (value) {
                    if (value == 'role') {
                      _changeMemberRole(member);
                    } else if (value == 'remove') {
                      _confirmRemoveMember(member);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'role',
                      child: Text(
                        'Change Role',
                        style: GoogleFonts.figtree(fontWeight: FontWeight.w600, color: AppColors.ink),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'remove',
                      child: Text(
                        'Remove & Transfer Records',
                        style: GoogleFonts.figtree(fontWeight: FontWeight.w600, color: AppColors.danger),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildInvitationsList(bool canManageTeam) {
    if (_invitations.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: AppTheme.flatCard(),
        child: Text(
          'No pending invitations right now.',
          textAlign: TextAlign.center,
          style: GoogleFonts.figtree(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.muted,
          ),
        ),
      );
    }

    return Column(
      children: _invitations.map((inv) {
        return Container(
          margin: const EdgeInsets.only(bottom: AppTheme.cardGap),
          padding: const EdgeInsets.all(AppTheme.cardPadding),
          decoration: AppTheme.flatCard(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.warningTint,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.warningBorder),
                    ),
                    child: const Icon(Icons.mail_outline_rounded, size: 18, color: AppColors.warningDark),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          inv.email,
                          style: GoogleFonts.figtree(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Invited as ${inv.displayRole} • Pending acceptance',
                          style: GoogleFonts.figtree(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (canManageTeam) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (inv.inviteLink != null) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _shareInviteLink(inv),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            foregroundColor: AppColors.primaryDeep,
                            backgroundColor: AppColors.primaryTint,
                            side: const BorderSide(color: AppColors.primaryTintBorder),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                            ),
                          ),
                          icon: const Icon(Icons.share_rounded, size: 16),
                          label: Text(
                            'Share Link',
                            style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: () => _copyInviteLink(inv),
                        tooltip: 'Copy Link',
                        icon: const Icon(Icons.copy_rounded, size: 18, color: AppColors.muted),
                      ),
                    ],
                    IconButton(
                      onPressed: () => _revokeInvitation(inv),
                      tooltip: 'Revoke Invitation',
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.danger),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      }).toList(),
    );
  }
}
