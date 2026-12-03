import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/theme.dart';
import '../models/workspace_team.dart';

/// Compact, responsive Owner Oversight filter & consolidation bar shared across
/// Dashboard, Invoices, Quotations, and Expenses.
///
/// Only renders for workspace owners who have at least one active team member so
/// solo users never see extra clutter.
class OwnerOversightFilterBar extends StatelessWidget {
  final WorkspaceSummary? workspace;
  final OversightScope scope;
  final List<WorkspaceMember> members;
  final bool isLoading;
  final bool isConsolidating;
  final ValueChanged<OversightScope> onScopeChanged;
  final VoidCallback onConsolidate;
  final String resourceLabel;

  const OwnerOversightFilterBar({
    super.key,
    required this.workspace,
    required this.scope,
    required this.members,
    this.isLoading = false,
    this.isConsolidating = false,
    required this.onScopeChanged,
    required this.onConsolidate,
    required this.resourceLabel,
  });

  @override
  Widget build(BuildContext context) {
    final ws = workspace;
    if (ws == null || !ws.isOwner || members.isEmpty) {
      return const SizedBox.shrink();
    }

    final validMembers = members
        .where((m) => m.userId != null && m.userId!.trim().isNotEmpty)
        .toList();
    if (validMembers.isEmpty) {
      return const SizedBox.shrink();
    }

    final effectiveScope = scope.appliesToWorkspace(ws.id)
        ? scope
        : OversightScope.consolidated(workspaceId: ws.id);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: AppTheme.flatCard(radius: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top header row: Oversight label + subtle loader on left, Consolidate pill on right
          Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.groups_rounded,
                      size: 16,
                      color: AppColors.primaryDeep,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Oversight',
                        style: GoogleFonts.figtree(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isLoading) ...[
                      const SizedBox(width: 8),
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: AppColors.primaryTint,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  onTap: isConsolidating ? null : onConsolidate,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.primaryTintBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isConsolidating)
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: AppColors.primaryDeep,
                            ),
                          )
                        else
                          const Icon(
                            Icons.sync_rounded,
                            size: 13,
                            color: AppColors.primaryDeep,
                          ),
                        const SizedBox(width: 5),
                        Text(
                          isConsolidating ? 'Consolidating' : 'Consolidate',
                          style: GoogleFonts.figtree(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDeep,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Scrollable scope chip strip
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildScopeChip(
                  label: 'All Team',
                  isSelected: effectiveScope.isConsolidated,
                  onTap: () => onScopeChanged(
                    OversightScope.consolidated(workspaceId: ws.id),
                  ),
                ),
                const SizedBox(width: 6),
                _buildScopeChip(
                  label: 'My Records',
                  isSelected: effectiveScope.isOwnerOnly,
                  onTap: () => onScopeChanged(
                    OversightScope.ownerOnly(workspaceId: ws.id),
                  ),
                ),
                ...validMembers.map((member) {
                  final uid = member.userId!.trim();
                  final isSelected =
                      effectiveScope.isMember && effectiveScope.memberId == uid;
                  return Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _buildScopeChip(
                      label: member.displayName,
                      isSelected: isSelected,
                      onTap: () => onScopeChanged(
                        OversightScope.member(
                          workspaceId: ws.id,
                          memberId: uid,
                          memberName: member.displayName,
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),

          // Subtle highlighted active-filter indicator with one-tap Reset
          if (effectiveScope.isMember || effectiveScope.isOwnerOnly) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.primaryTint,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.primaryTintBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.filter_alt_rounded,
                    size: 14,
                    color: AppColors.primaryDeep,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Showing ${effectiveScope.isMember ? effectiveScope.memberName : 'your own'} $resourceLabel',
                      style: GoogleFonts.figtree(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryDeep,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => onScopeChanged(
                      OversightScope.consolidated(workspaceId: ws.id),
                    ),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Text(
                        'Reset',
                        style: GoogleFonts.figtree(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScopeChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.background,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.figtree(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? AppColors.white : AppColors.inkSoft,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
