import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../core/constants.dart';
import '../models/workspace_team.dart';
import '../services/supabase_service.dart';
import '../services/workspace_service.dart';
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
  WorkspaceSubscriptionInfo? _subInfo;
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
      WorkspaceSubscriptionInfo? sub;

      if (active != null && active.id.isNotEmpty) {
        final detailResults = await Future.wait([
          WorkspaceService.getWorkspaceMembers(active.id),
          WorkspaceService.getWorkspaceInvitations(active.id),
          WorkspaceService.getWorkspaceSubscriptionInfo(active.id),
        ]);
        members = detailResults[0] as List<WorkspaceMember>;
        invites = detailResults[1] as List<WorkspaceInvitation>;
        sub = detailResults[2] as WorkspaceSubscriptionInfo;
      }

      if (mounted) {
        setState(() {
          _activeWorkspace = active;
          _allWorkspaces = all;
          _members = members;
          _invitations = invites;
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
              backgroundColor: Colors.red,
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
            backgroundColor: AppConstants.primary,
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
            backgroundColor: Colors.red,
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
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final text = '''
Hello! You've been invited to join *$bizName* on InvoiceNaija as *${invite.displayRole}*.

Click the link below to accept your team invitation and start working together:
$link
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
          content: Text('✅ Invite link copied to clipboard!'),
          backgroundColor: AppConstants.primary,
        ),
      );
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
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Invite Team Member',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.slate900,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: AppConstants.slate500),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    Text(
                      'Invite staff to collaborate inside ${ws.businessName}.',
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
                    ),
                    const SizedBox(height: 16),

                    if (errorMsg != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Text(
                          errorMsg!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: Colors.red.shade800,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],

                    Text(
                      'Staff Email Address',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.slate800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      style: GoogleFonts.plusJakartaSans(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'staff@company.ng',
                        prefixIcon: const Icon(Icons.mail_outline, size: 18, color: AppConstants.slate500),
                        filled: true,
                        fillColor: AppConstants.slate50,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppConstants.slate200),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppConstants.slate200),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppConstants.primary, width: 1.5),
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),
                    Text(
                      'Assign Role',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.slate800,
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
                            color: isSelected ? AppConstants.primaryLight.withValues(alpha: 0.45) : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected ? AppConstants.primary : AppConstants.slate200,
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                                size: 18,
                                color: isSelected ? AppConstants.primary : AppConstants.slate400,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      roleInfo.label,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppConstants.slate900,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      roleInfo.description,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        color: AppConstants.slate600,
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
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: submitting ? null : submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                        icon: submitting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Icon(Icons.person_add_alt_1_rounded, size: 18),
                        label: Text(
                          submitting ? 'Creating Invitation...' : 'Create Invitation Link',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                    ),
                  ],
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              const Icon(Icons.check_circle, color: AppConstants.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Invitation Ready!',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ],
          ),
          content: Text(
            'Invitation created for ${createdInvite.email} (${createdInvite.displayRole}). Share the invite link so they can join ${ws.businessName} right away.',
            style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate600),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _copyInviteLink(createdInvite);
              },
              child: const Text('Copy Link'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                _shareInviteLink(createdInvite);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.primary,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.share, size: 16),
              label: const Text('Share Link'),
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
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Change Role for ${member.name}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.slate900,
                  ),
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
                        color: isSelected
                            ? AppConstants.primaryLight.withValues(alpha: 0.45)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected ? AppConstants.primary : AppConstants.slate200,
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                            size: 18,
                            color: isSelected ? AppConstants.primary : AppConstants.slate400,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.label,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppConstants.slate900,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  r.description,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: AppConstants.slate500,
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
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).pop(selectedRole),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(
                      'Update Role',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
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
            content: Text('✅ Updated ${member.name} to ${TeamPermissions.getDisplayRole(picked)}'),
            backgroundColor: AppConstants.primary,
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
            backgroundColor: Colors.red,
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Remove Team Member?',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Remove ${member.name} (${member.email}) from ${ws.businessName}? Their invoices, quotations, customers, and expenses will be safely transferred to the business owner.',
          style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate600),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Remove'),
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
            content: Text('✅ Removed ${member.name} from workspace.'),
            backgroundColor: AppConstants.primary,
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
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _revokeInvitation(WorkspaceInvitation invite) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Revoke Invitation?',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Cancel the pending invitation for ${invite.email}? Their invite link will stop working immediately.',
          style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate600),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Revoke'),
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
            backgroundColor: AppConstants.slate800,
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
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Color _roleBadgeBg(String role) {
    switch (role.toLowerCase()) {
      case 'owner':
        return const Color(0xFFFEF3C7);
      case 'admin':
        return const Color(0xFFF3E8FF);
      case 'manager':
        return const Color(0xFFE0E7FF);
      case 'accountant':
        return const Color(0xFFDBEAFE);
      case 'sales':
        return const Color(0xFFDCFCE7);
      default:
        return AppConstants.slate100;
    }
  }

  Color _roleBadgeText(String role) {
    switch (role.toLowerCase()) {
      case 'owner':
        return const Color(0xFF92400E);
      case 'admin':
        return const Color(0xFF6B21A8);
      case 'manager':
        return const Color(0xFF3730A3);
      case 'accountant':
        return const Color(0xFF1E40AF);
      case 'sales':
        return const Color(0xFF166534);
      default:
        return AppConstants.slate700;
    }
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
        backgroundColor: AppConstants.slate50,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_didSwitchWorkspace),
          ),
          title: Text(
            'Team Workspace',
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w800,
              fontSize: 18,
              color: AppConstants.slate900,
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh, color: AppConstants.slate600),
              tooltip: 'Refresh Team',
              onPressed: _loadAll,
            ),
          ],
        ),
        floatingActionButton: canInvite
            ? FloatingActionButton.extended(
                onPressed: _openInviteSheet,
                backgroundColor: AppConstants.primary,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: Text(
                  'Invite Staff',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
                ),
              )
            : null,
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: AppConstants.primary))
            : RefreshIndicator(
                color: AppConstants.primary,
                onRefresh: _loadAll,
                child: ws == null
                    ? ListView(
                        padding: const EdgeInsets.all(24),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppConstants.slate200),
                            ),
                            child: Column(
                              children: [
                                const Icon(Icons.groups_rounded, size: 48, color: AppConstants.primary),
                                const SizedBox(height: 12),
                                Text(
                                  'No Business Workspace Yet',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: AppConstants.slate900,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Complete your Business Profile in Settings first to create your workspace and invite staff members.',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    color: AppConstants.slate500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                        children: [
                          // 1. Active Workspace Hero Card
                          _buildActiveWorkspaceCard(ws, usedSeats),
                          const SizedBox(height: 16),

                          // 2. Workspace Switcher (if multiple workspaces)
                          if (_allWorkspaces.length > 1) ...[
                            _buildWorkspaceSwitcher(ws),
                            const SizedBox(height: 16),
                          ],

                          // 3. Business Plan / Seat Usage Banner
                          if (canManageTeam) ...[
                            _buildSeatStatusCard(usedSeats),
                            const SizedBox(height: 16),
                          ],

                          // 4. Active Team Members Section
                          _buildSectionHeader(
                            'Active Team Members',
                            '${_members.length + (ws.isOwner && !_members.any((m) => m.isOwner) ? 1 : 0)} total',
                          ),
                          const SizedBox(height: 8),
                          _buildMembersList(ws, canManageTeam),

                          const SizedBox(height: 20),

                          // 5. Pending Invitations Section
                          if (canManageTeam || _invitations.isNotEmpty) ...[
                            _buildSectionHeader(
                              'Pending Invitations',
                              '${_invitations.length} pending',
                            ),
                            const SizedBox(height: 8),
                            _buildInvitationsList(canManageTeam),
                          ],
                        ],
                      ),
              ),
      ),
    );
  }

  Widget _buildActiveWorkspaceCard(WorkspaceSummary ws, int usedSeats) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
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
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ws.logoUrl != null && ws.logoUrl!.isNotEmpty
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          ws.logoUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(Icons.business_rounded, color: Colors.white, size: 24),
                        ),
                      )
                    : const Icon(Icons.business_rounded, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ACTIVE WORKSPACE',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: const Color(0xFF4ADE80),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ws.businessName,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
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
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Your Role: ${ws.displayRole}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF16A34A).withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$usedSeats / ${TeamPermissions.maxStaffSeats} Staff Seats Used',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF86EFAC),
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppConstants.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.swap_horiz_rounded, color: AppConstants.primary, size: 18),
              const SizedBox(width: 6),
              Text(
                'Switch Workspace (${_allWorkspaces.length})',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppConstants.slate900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ..._allWorkspaces.map((w) {
            final isCurrent = w.id == active.id;
            return InkWell(
              onTap: _switching ? null : () => _switchWorkspace(w),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isCurrent ? AppConstants.primaryLight.withValues(alpha: 0.45) : AppConstants.slate50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isCurrent ? AppConstants.primary : AppConstants.slate200,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isCurrent ? Icons.check_circle : Icons.business_outlined,
                      size: 18,
                      color: isCurrent ? AppConstants.primary : AppConstants.slate500,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            w.businessName,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppConstants.slate900,
                            ),
                          ),
                          Text(
                            w.displayRole,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              color: AppConstants.slate500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isCurrent)
                      Text(
                        'ACTIVE',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.primaryDark,
                        ),
                      )
                    else
                      Text(
                        'Switch',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.primary,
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: canInvite ? const Color(0xFFF0FDF4) : Colors.amber.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: canInvite ? const Color(0xFFBBF7D0) : Colors.amber.shade200,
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
                color: canInvite ? AppConstants.primaryDark : Colors.amber.shade800,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  canInvite ? (_subInfo?.planName ?? 'Business Workspace Active') : 'Unlock Team Collaboration',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: canInvite ? const Color(0xFF166534) : Colors.amber.shade900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            canInvite
                ? 'You are using $usedSeats of ${TeamPermissions.maxStaffSeats} available staff seats. Invited members share your company branding and invoicing workspace.'
                : 'Upgrade to the Business Workspace plan (₦5,000/mo or ₦50,000/yr) on web to invite up to 5 staff members with role-based permissions.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: canInvite ? const Color(0xFF15803D) : Colors.amber.shade900,
            ),
          ),
          if (!canInvite) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 42,
              child: ElevatedButton.icon(
                onPressed: () => AppConstants.launchWebPricing(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.slate900,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: Text(
                  'Upgrade to Business Workspace ↗',
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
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
        Text(
          title,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: AppConstants.slate900,
          ),
        ),
        Text(
          subtitle,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppConstants.slate500,
          ),
        ),
      ],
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
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppConstants.slate200),
        ),
        child: Text(
          'No active team members yet. Tap "Invite Staff" to add your team.',
          textAlign: TextAlign.center,
          style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppConstants.slate500),
        ),
      );
    }

    return Column(
      children: items.map((member) {
        final isSelf = member.userId != null && member.userId == SupabaseService.currentUser?.id;
        final canModify = canManageTeam && !member.isOwner && !isSelf;

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppConstants.slate200),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: _roleBadgeBg(member.role),
                child: Text(
                  member.name.isNotEmpty ? member.name[0].toUpperCase() : 'T',
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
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
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppConstants.slate900,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isSelf) ...[
                          const SizedBox(width: 6),
                          Text(
                            '(You)',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppConstants.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      member.email,
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppConstants.slate500),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _roleBadgeBg(member.role),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        member.displayRole,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: _roleBadgeText(member.role),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (canModify)
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: AppConstants.slate500),
                  onSelected: (value) {
                    if (value == 'role') {
                      _changeMemberRole(member);
                    } else if (value == 'remove') {
                      _confirmRemoveMember(member);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'role', child: Text('Change Role')),
                    const PopupMenuItem(
                      value: 'remove',
                      child: Text('Remove & Transfer Records', style: TextStyle(color: Colors.red)),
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
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppConstants.slate200),
        ),
        child: Text(
          'No pending invitations right now.',
          textAlign: TextAlign.center,
          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppConstants.slate500),
        ),
      );
    }

    return Column(
      children: _invitations.map((inv) {
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppConstants.slate200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    radius: 18,
                    backgroundColor: Color(0xFFFEF3C7),
                    child: Icon(Icons.mail_outline_rounded, size: 18, color: Color(0xFFB45309)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          inv.email,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.slate900,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Invited as ${inv.displayRole} • Pending acceptance',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: AppConstants.slate500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (canManageTeam) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (inv.inviteLink != null) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _shareInviteLink(inv),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppConstants.primary,
                            side: const BorderSide(color: AppConstants.primary),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          icon: const Icon(Icons.share, size: 15),
                          label: Text(
                            'Share Link',
                            style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: () => _copyInviteLink(inv),
                        tooltip: 'Copy Link',
                        icon: const Icon(Icons.copy_rounded, size: 18, color: AppConstants.slate600),
                      ),
                    ],
                    IconButton(
                      onPressed: () => _revokeInvitation(inv),
                      tooltip: 'Revoke Invitation',
                      icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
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
