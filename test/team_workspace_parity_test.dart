import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:invoicenaija_mobile/models/invoice.dart';
import 'package:invoicenaija_mobile/models/quotation.dart';
import 'package:invoicenaija_mobile/models/workspace_team.dart';
import 'package:invoicenaija_mobile/services/error_logger_service.dart';
import 'package:invoicenaija_mobile/services/local_cache_service.dart';
import 'package:invoicenaija_mobile/services/supabase_service.dart';
import 'package:invoicenaija_mobile/services/workspace_service.dart';
import 'package:invoicenaija_mobile/widgets/owner_oversight_filter_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  WorkspaceSummary makeWs(
    String role, {
    bool isOwner = false,
    Map<String, dynamic>? customPermissions,
  }) {
    return WorkspaceSummary.fromBusinessProfile(
      {
        'id': 'biz-1',
        'business_name': 'Lagos Tech Ltd',
        'user_id': 'owner-uid',
        'email': 'owner@lagostech.ng',
        'currency': 'NGN',
      },
      userRole: role,
      isOwner: isOwner,
      customPermissions: customPermissions,
    );
  }

  group('TeamPermissions & WorkspaceSummary 21 Canonical Permissions', () {
    test('Canonical key list contains all 21 expected permissions', () {
      expect(TeamPermissions.canonicalKeys.length, 21);
      expect(TeamPermissions.canonicalKeys, containsAll([
        'view_invoices',
        'manage_invoices',
        'record_payments',
        'view_quotations',
        'manage_quotations',
        'manage_customers',
        'view_expenses',
        'manage_expenses',
        'view_all_invoices',
        'manage_all_invoices',
        'view_all_quotations',
        'manage_all_quotations',
        'view_all_customers',
        'manage_all_customers',
        'view_all_expenses',
        'manage_all_expenses',
        'view_costs_and_profit',
        'view_reports',
        'manage_workspace_settings',
        'manage_team',
        'renew_subscription',
      ]));
    });

    test('Owner and Admin grant all 21 canonical getters', () {
      final owner = makeWs('owner', isOwner: true);
      final admin = makeWs('admin');

      for (final ws in [owner, admin]) {
        expect(ws.canViewInvoices, isTrue);
        expect(ws.canManageInvoices, isTrue);
        expect(ws.canCreateInvoice, isTrue);
        expect(ws.canRecordPayments, isTrue);
        expect(ws.canViewQuotations, isTrue);
        expect(ws.canManageQuotations, isTrue);
        expect(ws.canManageCustomers, isTrue);
        expect(ws.canViewExpenses, isTrue);
        expect(ws.canManageExpenses, isTrue);
        expect(ws.canViewAllInvoices, isTrue);
        expect(ws.canManageAllInvoices, isTrue);
        expect(ws.canViewAllQuotations, isTrue);
        expect(ws.canManageAllQuotations, isTrue);
        expect(ws.canViewAllCustomers, isTrue);
        expect(ws.canManageAllCustomers, isTrue);
        expect(ws.canViewAllExpenses, isTrue);
        expect(ws.canManageAllExpenses, isTrue);
        expect(ws.canViewCostsAndProfit, isTrue);
        expect(ws.canViewReports, isTrue);
        expect(ws.canManageSettings, isTrue);
        expect(ws.canManageTeam, isTrue);
        expect(ws.canRenewSubscription, isTrue);
        expect(ws.grantedPermissionCount, 21);
      }
    });

    test('Accountant preset exposes exact financial permissions without team/settings admin', () {
      final acc = makeWs('accountant');

      expect(acc.canViewInvoices, isTrue);
      expect(acc.canManageInvoices, isTrue);
      expect(acc.canRecordPayments, isTrue);
      expect(acc.canViewQuotations, isTrue);
      expect(acc.canManageQuotations, isTrue);
      expect(acc.canManageCustomers, isTrue);
      expect(acc.canViewExpenses, isTrue);
      expect(acc.canManageExpenses, isTrue);
      expect(acc.canViewAllInvoices, isTrue);
      expect(acc.canManageAllInvoices, isFalse);
      expect(acc.canViewAllQuotations, isTrue);
      expect(acc.canManageAllQuotations, isFalse);
      expect(acc.canViewAllCustomers, isTrue);
      expect(acc.canManageAllCustomers, isFalse);
      expect(acc.canViewAllExpenses, isTrue);
      expect(acc.canManageAllExpenses, isTrue);
      expect(acc.canViewCostsAndProfit, isTrue);
      expect(acc.canViewReports, isTrue);
      expect(acc.canManageSettings, isFalse);
      expect(acc.canManageTeam, isFalse);
      expect(acc.canRenewSubscription, isFalse);
    });

    test('Sales preset is scoped to own sales documents with zero payments/expenses/costs', () {
      final sales = makeWs('sales');

      expect(sales.canViewInvoices, isTrue);
      expect(sales.canManageInvoices, isTrue);
      expect(sales.canRecordPayments, isFalse);
      expect(sales.canViewQuotations, isTrue);
      expect(sales.canManageQuotations, isTrue);
      expect(sales.canManageCustomers, isTrue);
      expect(sales.canViewExpenses, isFalse);
      expect(sales.canManageExpenses, isFalse);
      expect(sales.canViewAllInvoices, isFalse);
      expect(sales.canManageAllInvoices, isFalse);
      expect(sales.canViewAllQuotations, isFalse);
      expect(sales.canManageAllQuotations, isFalse);
      expect(sales.canViewAllCustomers, isFalse);
      expect(sales.canManageAllCustomers, isFalse);
      expect(sales.canViewAllExpenses, isFalse);
      expect(sales.canManageAllExpenses, isFalse);
      expect(sales.canViewCostsAndProfit, isFalse);
      expect(sales.canViewReports, isFalse);
      expect(sales.canManageSettings, isFalse);
      expect(sales.canManageTeam, isFalse);
      expect(sales.canRenewSubscription, isFalse);
    });

    test('Viewer preset is strictly read-only for assigned invoices and quotations', () {
      final viewer = makeWs('viewer');

      expect(viewer.canViewInvoices, isTrue);
      expect(viewer.canViewQuotations, isTrue);
      expect(viewer.canManageInvoices, isFalse);
      expect(viewer.canCreateInvoice, isFalse);
      expect(viewer.canRecordPayments, isFalse);
      expect(viewer.canManageQuotations, isFalse);
      expect(viewer.canManageCustomers, isFalse);
      expect(viewer.canViewExpenses, isFalse);
      expect(viewer.canManageExpenses, isFalse);
      expect(viewer.canViewAllInvoices, isFalse);
      expect(viewer.canManageAllInvoices, isFalse);
      expect(viewer.canViewAllQuotations, isFalse);
      expect(viewer.canManageAllQuotations, isFalse);
      expect(viewer.canViewAllCustomers, isFalse);
      expect(viewer.canManageAllCustomers, isFalse);
      expect(viewer.canViewAllExpenses, isFalse);
      expect(viewer.canManageAllExpenses, isFalse);
      expect(viewer.canViewCostsAndProfit, isFalse);
      expect(viewer.canViewReports, isFalse);
      expect(viewer.canManageSettings, isFalse);
      expect(viewer.canManageTeam, isFalse);
      expect(viewer.canRenewSubscription, isFalse);
      expect(viewer.grantedPermissionCount, 2);
    });

    test('Explicit false custom permission overrides MUST return false even on admin or sales', () {
      final restrictedAdmin = makeWs(
        'admin',
        customPermissions: {
          'manage_team': false,
          'renew_subscription': false,
          'view_costs_and_profit': false,
        },
      );
      expect(restrictedAdmin.canManageTeam, isFalse);
      expect(restrictedAdmin.canRenewSubscription, isFalse);
      expect(restrictedAdmin.canViewCostsAndProfit, isFalse);
      // Unspecified admin keys remain true
      expect(restrictedAdmin.canManageSettings, isTrue);

      final restrictedSales = makeWs(
        'sales',
        customPermissions: {
          'manage_invoices': false,
          'manage_customers': false,
          'record_payments': true,
        },
      );
      expect(restrictedSales.canManageInvoices, isFalse);
      expect(restrictedSales.canManageCustomers, isFalse);
      expect(restrictedSales.canRecordPayments, isTrue);
    });

    test('Metadata keys (raw_token, role_title, custom_role_title) are stripped/filtered out', () {
      final rawPerms = <String, dynamic>{
        'view_invoices': true,
        'manage_invoices': false,
        'raw_token': 'super-secret-plaintext-invite-token',
        'role_title': 'Sales Representative',
        'custom_role_title': 'Field Agent',
      };

      final ws = makeWs('sales', customPermissions: rawPerms);
      expect(ws.customPermissions.containsKey('raw_token'), isFalse);
      expect(ws.cleanCustomPermissions.containsKey('raw_token'), isFalse);
      expect(ws.cleanCustomPermissions.containsKey('role_title'), isFalse);
      expect(ws.cleanCustomPermissions.containsKey('custom_role_title'), isFalse);
      expect(ws.effectivePermissions.containsKey('raw_token'), isFalse);
      expect(ws.effectivePermissions.containsKey('role_title'), isFalse);
      expect(ws.effectivePermissions.containsKey('custom_role_title'), isFalse);
      expect(TeamPermissions.hasPermission('sales', 'raw_token', rawPerms), isFalse);
      expect(TeamPermissions.hasPermission('admin', 'raw_token', rawPerms), isFalse);
      expect(ws.displayRole, 'Sales Representative');

      final member = WorkspaceMember.fromMap({
        'id': 'mem-1',
        'user_id': 'staff-1',
        'business_profile_id': 'biz-1',
        'role': 'sales',
        'invited_email': 'ada@company.ng',
        'status': 'active',
        'custom_permissions': rawPerms,
      });
      expect(member.customPermissions.containsKey('raw_token'), isFalse);
      expect(member.cleanCustomPermissions.keys, containsAll(['view_invoices', 'manage_invoices']));
      expect(member.cleanCustomPermissions.length, 2);
      expect(member.effectivePermissions.length, 21);
    });
  });

  group('Ownership-Scoped Edit Helpers', () {
    test('Owner and Admin can always edit any record regardless of createdBy', () {
      final owner = makeWs('owner', isOwner: true);
      final admin = makeWs('admin');

      for (final ws in [owner, admin]) {
        expect(ws.canEditInvoice('other-uid', 'me-uid'), isTrue);
        expect(ws.canEditQuotation('other-uid', 'me-uid'), isTrue);
        expect(ws.canEditCustomer('other-uid', 'me-uid'), isTrue);
        expect(ws.canEditExpense('other-uid', 'me-uid'), isTrue);
      }
    });

    test('Sales can edit own invoices/quotations/customers, not other staff records or expenses', () {
      final sales = makeWs('sales');

      expect(sales.canEditInvoice('sales-1', 'sales-1'), isTrue);
      expect(sales.canEditInvoice(null, 'sales-1'), isTrue);
      expect(sales.canEditInvoice('other-user', 'sales-1'), isFalse);

      expect(sales.canEditQuotation('sales-1', 'sales-1'), isTrue);
      expect(sales.canEditQuotation('other-user', 'sales-1'), isFalse);

      expect(sales.canEditCustomer('sales-1', 'sales-1'), isTrue);
      expect(sales.canEditCustomer('other-user', 'sales-1'), isFalse);

      expect(sales.canEditExpense('sales-1', 'sales-1'), isFalse);
      expect(sales.canEditExpense('other-user', 'sales-1'), isFalse);
    });

    test('Accountant can edit all expenses, and only own invoices/quotations/customers', () {
      final acc = makeWs('accountant');

      expect(acc.canEditExpense('other-user', 'acc-1'), isTrue);
      expect(acc.canEditInvoice('acc-1', 'acc-1'), isTrue);
      expect(acc.canEditInvoice('other-user', 'acc-1'), isFalse);
      expect(acc.canEditQuotation('other-user', 'acc-1'), isFalse);
      expect(acc.canEditCustomer('other-user', 'acc-1'), isFalse);
    });

    test('Viewer cannot edit any document even if createdBy matches', () {
      final viewer = makeWs('viewer');

      expect(viewer.canEditInvoice('viewer-1', 'viewer-1'), isFalse);
      expect(viewer.canEditQuotation('viewer-1', 'viewer-1'), isFalse);
      expect(viewer.canEditCustomer('viewer-1', 'viewer-1'), isFalse);
      expect(viewer.canEditExpense('viewer-1', 'viewer-1'), isFalse);
    });
  });

  group('Quotation Cost Stripping Helper', () {
    test('Strips all private cost fields when canViewCostsAndProfit is false', () {
      final rawItems = [
        {
          'description': '5kVA Inverter',
          'quantity': 2,
          'unit_price': 850000,
          'cost_price': 620000,
          'costPrice': 620000,
          'unit_cost': 620000,
          'unitCost': 620000,
          'cost': 620000,
        },
      ];

      final stripped = SupabaseService.sanitizeQuotationItemsForRole(
        rawItems,
        canViewCostsAndProfit: false,
      );
      expect(stripped.length, 1);
      expect(stripped.first['description'], '5kVA Inverter');
      expect(stripped.first['unit_price'], 850000);
      expect(stripped.first.containsKey('cost_price'), isFalse);
      expect(stripped.first.containsKey('costPrice'), isFalse);
      expect(stripped.first.containsKey('unit_cost'), isFalse);
      expect(stripped.first.containsKey('unitCost'), isFalse);
      expect(stripped.first.containsKey('cost'), isFalse);

      // And preserves costs when permitted
      final preserved = SupabaseService.sanitizeQuotationItemsForRole(
        rawItems,
        canViewCostsAndProfit: true,
      );
      expect(preserved.first['cost_price'], 620000);
    });

    test('stripPrivateCostsFromQuotations clears in-memory item costPrice', () {
      final quote = Quotation(
        id: 'qt-1',
        quotationNumber: 'QT-2026-0001',
        customerName: 'Acme Corp',
        items: [
          InvoiceItem(description: 'Cable', quantity: 5, unitPrice: 10000, costPrice: 6000),
        ],
        subTotal: 50000,
        vatEnabled: false,
        vatAmount: 0,
        totalAmount: 50000,
        createdAt: DateTime.now(),
      );
      expect(quote.hasCostData, isTrue);

      SupabaseService.stripPrivateCostsFromQuotations([quote]);
      expect(quote.hasCostData, isFalse);
      expect(quote.items.first.costPrice, isNull);
    });
  });

  group('Receipt Number Formatting (No Double-Year Bug)', () {
    test('Formats INV-2026-0001 as REC-2026-0001 instead of REC-2026-20260001', () {
      expect(
        SupabaseService.formatReceiptNumber('INV-2026-0001', year: 2026),
        'REC-2026-0001',
      );
      expect(
        SupabaseService.formatReceiptNumber('INV-2025-0042', year: 2026),
        'REC-2026-0042',
      );
      expect(
        SupabaseService.formatReceiptNumber('INV-7', year: 2026),
        'REC-2026-0007',
      );
      expect(
        SupabaseService.formatReceiptNumber('20260019', year: 2026),
        'REC-2026-0019',
      );
      expect(
        SupabaseService.formatReceiptNumber('INV-2026-12345', year: 2026),
        'REC-2026-12345',
      );
      expect(
        SupabaseService.formatReceiptNumber('', year: 2026),
        'REC-2026-0001',
      );
    });
  });

  group('Strict Owner Determination (No Email Spoofing)', () {
    test('Returns true ONLY when business_profiles.user_id matches userId', () {
      final bp = {
        'id': 'biz-1',
        'user_id': 'owner-uuid-123',
        'email': 'shared-inbox@company.ng',
      };

      expect(WorkspaceService.isWorkspaceOwner(bp, 'owner-uuid-123'), isTrue);
      // Different user_id MUST NEVER be treated as owner even if emails match
      expect(WorkspaceService.isWorkspaceOwner(bp, 'attacker-uuid-999'), isFalse);
      expect(WorkspaceService.isWorkspaceOwner(bp, ''), isFalse);
      expect(WorkspaceService.isWorkspaceOwner(bp, null), isFalse);
      expect(WorkspaceService.isWorkspaceOwner(null, 'owner-uuid-123'), isFalse);
    });
  });

  group('Business Subscription Evaluation & Cross-Workspace Isolation', () {
    test('Active and in-grace-period subscriptions evaluate accurately', () {
      final now = DateTime.utc(2026, 6, 15);
      final activeRow = {
        'business_profile_id': 'biz-a',
        'status': 'active',
        'plan_id': 'business_monthly',
        'end_at': DateTime.utc(2026, 7, 15).toIso8601String(),
      };
      final graceRow = {
        'business_profile_id': 'biz-a',
        'status': 'in_grace_period',
        'plan_id': 'business_annual',
        'end_at': DateTime.utc(2026, 6, 10).toIso8601String(),
        'grace_period_ends_at': DateTime.utc(2026, 6, 20).toIso8601String(),
      };

      expect(WorkspaceService.isBusinessSubscriptionActive(activeRow, now: now), isTrue);
      expect(WorkspaceService.isBusinessSubscriptionActive(graceRow, now: now), isTrue);

      final eval = WorkspaceService.evaluateBusinessSubscriptions(
        [activeRow],
        businessProfileId: 'biz-a',
        now: now,
      );
      expect(eval.hasActive, isTrue);
      expect(eval.hasExpired, isFalse);
      expect(eval.activePlanId, 'business_monthly');
    });

    test('Expired subscription evaluates inactive for BOTH owners and invited staff', () {
      final now = DateTime.utc(2026, 6, 15);
      final expiredRow = {
        'business_profile_id': 'biz-a',
        'status': 'active', // stale status with past end_at
        'plan_id': 'business_monthly',
        'end_at': DateTime.utc(2026, 6, 1).toIso8601String(),
      };
      final expiredGraceRow = {
        'business_profile_id': 'biz-a',
        'status': 'in_grace_period',
        'plan_id': 'business_monthly',
        'end_at': DateTime.utc(2026, 6, 1).toIso8601String(),
        'grace_period_ends_at': DateTime.utc(2026, 6, 5).toIso8601String(),
      };

      expect(WorkspaceService.isBusinessSubscriptionActive(expiredRow, now: now), isFalse);
      expect(WorkspaceService.isBusinessSubscriptionActive(expiredGraceRow, now: now), isFalse);

      final eval = WorkspaceService.evaluateBusinessSubscriptions(
        [expiredRow, expiredGraceRow],
        businessProfileId: 'biz-a',
        now: now,
      );
      expect(eval.hasActive, isFalse);
      expect(eval.hasExpired, isTrue);
    });

    test('Active subscription on Workspace B does NOT bleed into Workspace A', () {
      final now = DateTime.utc(2026, 6, 15);
      final otherWorkspaceSub = {
        'business_profile_id': 'biz-b',
        'owner_user_id': 'owner-1',
        'status': 'active',
        'plan_id': 'business_annual',
        'end_at': DateTime.utc(2027, 6, 15).toIso8601String(),
      };

      final evalForA = WorkspaceService.evaluateBusinessSubscriptions(
        [otherWorkspaceSub],
        businessProfileId: 'biz-a',
        now: now,
      );
      expect(evalForA.hasActive, isFalse);
      expect(evalForA.hasExpired, isFalse);

      final evalForB = WorkspaceService.evaluateBusinessSubscriptions(
        [otherWorkspaceSub],
        businessProfileId: 'biz-b',
        now: now,
      );
      expect(evalForB.hasActive, isTrue);
    });
  });

  group('Workspace Cache Persistence, Epoch Guard & Error Allowlisting', () {
    test('LocalCacheService persists active workspace scoped to userId and wipes on clearAll', () async {
      SharedPreferences.setMockInitialValues({});
      await LocalCacheService.init();

      final salesWs = makeWs(
        'sales',
        customPermissions: {'raw_token': 'secret-token', 'view_invoices': true},
      );
      await LocalCacheService.saveActiveWorkspace(salesWs, userId: 'user-sales');

      final loaded = LocalCacheService.getActiveWorkspace(expectedUserId: 'user-sales');
      expect(loaded, isNotNull);
      expect(loaded!.id, 'biz-1');
      expect(loaded.userRole, 'sales');
      expect(loaded.canViewExpenses, isFalse);
      expect(loaded.customPermissions.containsKey('raw_token'), isFalse);

      // Different user must NOT receive cached workspace from previous account
      expect(LocalCacheService.getActiveWorkspace(expectedUserId: 'user-other'), isNull);

      await LocalCacheService.clearAll();
      expect(LocalCacheService.getActiveWorkspace(expectedUserId: 'user-sales'), isNull);
    });

    test('WorkspaceService cacheEpoch increments on cache invalidation', () {
      final before = WorkspaceService.cacheEpoch;
      WorkspaceService.clearMemoryCache();
      expect(WorkspaceService.cacheEpoch, greaterThan(before));
    });

    test('ErrorLoggerService preserves WorkspaceValidationException without masking', () {
      const msg = 'Your workspace role (Viewer) does not have permission to create invoices.';
      final masked = ErrorLoggerService.maskAndLog(
        const WorkspaceValidationException(msg),
        context: 'create_invoice',
        sendToRemoteLog: false,
      );
      expect(masked.isAllowlistedUserMessage, isTrue);
      expect(masked.userMessage, msg);
    });
  });

  group('Owner Oversight Scope, WorkspaceService State & Consolidation', () {
    setUp(() {
      WorkspaceService.clearMemoryCache();
    });

    tearDown(() {
      WorkspaceService.clearMemoryCache();
    });

    test('OversightScope constructors, equality, label, and appliesToWorkspace', () {
      const allGlobal = OversightScope.consolidated();
      const allWs1 = OversightScope.consolidated(workspaceId: 'biz-1');
      const mineWs1 = OversightScope.ownerOnly(workspaceId: 'biz-1');
      const memberA = OversightScope.member(
        workspaceId: 'biz-1',
        memberId: 'staff-1',
        memberName: 'Ada Okafor',
      );
      const memberACopy = OversightScope.member(
        workspaceId: 'biz-1',
        memberId: 'staff-1',
        memberName: 'Ada Okafor',
      );
      const memberB = OversightScope.member(
        workspaceId: 'biz-1',
        memberId: 'staff-2',
        memberName: 'Chidi Eze',
      );

      expect(allGlobal.isConsolidated, isTrue);
      expect(allGlobal.isOwnerOnly, isFalse);
      expect(allGlobal.isMember, isFalse);
      expect(allGlobal.label, 'All Team');
      expect(allGlobal.appliesToWorkspace('biz-1'), isTrue);
      expect(allGlobal.appliesToWorkspace(null), isFalse);
      expect(allGlobal.appliesToWorkspace(''), isFalse);

      expect(allWs1.appliesToWorkspace('biz-1'), isTrue);
      expect(allWs1.appliesToWorkspace('biz-2'), isFalse);

      expect(mineWs1.isOwnerOnly, isTrue);
      expect(mineWs1.label, 'My Records');
      expect(mineWs1.appliesToWorkspace('biz-1'), isTrue);
      expect(mineWs1.appliesToWorkspace('biz-2'), isFalse);

      expect(memberA.isMember, isTrue);
      expect(memberA.label, 'Ada Okafor');
      expect(memberA.appliesToWorkspace('biz-1'), isTrue);
      expect(memberA.appliesToWorkspace('biz-2'), isFalse);

      expect(memberA, equals(memberACopy));
      expect(memberA.hashCode, equals(memberACopy.hashCode));
      expect(memberA, isNot(equals(memberB)));
    });

    test('WorkspaceService oversight state isolates workspaces and resets on clearMemoryCache', () {
      const staffScope = OversightScope.member(
        workspaceId: 'biz-1',
        memberId: 'staff-1',
        memberName: 'Ada Okafor',
      );

      WorkspaceService.setOversightScope(staffScope);
      expect(WorkspaceService.getOversightScope('biz-1'), equals(staffScope));

      // Different or null workspaceId must automatically fall back to consolidated
      expect(WorkspaceService.getOversightScope('biz-2').isConsolidated, isTrue);
      expect(WorkspaceService.getOversightScope(null).isConsolidated, isTrue);
      expect(WorkspaceService.getOversightScope('').isConsolidated, isTrue);

      // clearMemoryCache() resets oversight scope so nothing leaks across workspace switches/sign-outs
      WorkspaceService.clearMemoryCache();
      expect(WorkspaceService.oversightScopeNotifier.value.isConsolidated, isTrue);
      expect(WorkspaceService.getOversightScope('biz-1').isConsolidated, isTrue);

      // Explicit resetOversightScope works cleanly
      WorkspaceService.setOversightScope(const OversightScope.ownerOnly(workspaceId: 'biz-1'));
      expect(WorkspaceService.getOversightScope('biz-1').isOwnerOnly, isTrue);
      WorkspaceService.resetOversightScope();
      expect(WorkspaceService.getOversightScope('biz-1').isConsolidated, isTrue);
    });

    test('filterActiveNonOwnerMembers keeps only active non-owner deduplicated members', () {
      final members = [
        const WorkspaceMember(
          id: 'm-owner',
          userId: 'owner-uid',
          businessProfileId: 'biz-1',
          role: 'owner',
          displayRole: 'Owner',
          email: 'owner@lagostech.ng',
          name: 'Owner',
          status: 'active',
          isOwner: true,
        ),
        const WorkspaceMember(
          id: 'm-owner-alias',
          userId: 'owner-uid',
          businessProfileId: 'biz-1',
          role: 'admin',
          displayRole: 'Administrator',
          email: 'owner@lagostech.ng',
          name: 'Owner Alias',
          status: 'active',
        ),
        const WorkspaceMember(
          id: 'm-1',
          userId: 'staff-1',
          businessProfileId: 'biz-1',
          role: 'sales',
          displayRole: 'Sales Representative',
          email: 'ada@lagostech.ng',
          name: 'Ada Okafor',
          status: 'active',
        ),
        const WorkspaceMember(
          id: 'm-1-dup',
          userId: 'staff-1',
          businessProfileId: 'biz-1',
          role: 'sales',
          displayRole: 'Sales Representative',
          email: 'ada@lagostech.ng',
          name: 'Ada Duplicate',
          status: 'active',
        ),
        const WorkspaceMember(
          id: 'm-2-inactive',
          userId: 'staff-2',
          businessProfileId: 'biz-1',
          role: 'staff',
          displayRole: 'Staff Member',
          email: 'inactive@lagostech.ng',
          name: 'Inactive Staff',
          status: 'removed',
        ),
        const WorkspaceMember(
          id: 'm-3-empty-uid',
          userId: '',
          businessProfileId: 'biz-1',
          role: 'staff',
          displayRole: 'Staff Member',
          email: 'pending@lagostech.ng',
          name: 'Pending Staff',
          status: 'active',
        ),
      ];

      final filtered = WorkspaceService.filterActiveNonOwnerMembers(
        members,
        ownerUserId: 'owner-uid',
      );
      expect(filtered.length, 1);
      expect(filtered.first.userId, 'staff-1');
      expect(filtered.first.displayName, 'Ada Okafor');
    });

    test('consolidateWorkspace clears caches, bumps epoch, resets scope, and notifies listeners', () async {
      SharedPreferences.setMockInitialValues({});
      await LocalCacheService.init();
      await LocalCacheService.saveActiveWorkspace(
        makeWs('owner', isOwner: true),
        userId: 'owner-uid',
      );

      WorkspaceService.setOversightScope(
        const OversightScope.member(
          workspaceId: 'biz-1',
          memberId: 'staff-1',
          memberName: 'Ada Okafor',
        ),
      );
      final epochBefore = WorkspaceService.cacheEpoch;
      final versionBefore = WorkspaceService.workspaceVersion.value;

      await WorkspaceService.consolidateWorkspace('biz-1');

      expect(WorkspaceService.cacheEpoch, greaterThan(epochBefore));
      expect(WorkspaceService.workspaceVersion.value, greaterThan(versionBefore));
      expect(WorkspaceService.lastConsolidatedAt, isNotNull);
      expect(WorkspaceService.oversightScopeNotifier.value.isConsolidated, isTrue);
      expect(WorkspaceService.oversightScopeNotifier.value.workspaceId, 'biz-1');
      expect(LocalCacheService.getActiveWorkspace(expectedUserId: 'owner-uid'), isNull);
    });
  });

  group('SupabaseService.matchesOversightScope Attribution Rules', () {
    const ownerId = 'owner-uid';
    const staffId = 'staff-ada';
    const otherStaffId = 'staff-chidi';

    const allScope = OversightScope.consolidated(workspaceId: 'biz-1');
    const mineScope = OversightScope.ownerOnly(workspaceId: 'biz-1');
    const staffScope = OversightScope.member(
      workspaceId: 'biz-1',
      memberId: staffId,
      memberName: 'Ada Okafor',
    );
    const otherStaffScope = OversightScope.member(
      workspaceId: 'biz-1',
      memberId: otherStaffId,
      memberName: 'Chidi Eze',
    );

    test('Staff RPC invoice (user_id=owner, created_by=staff) matches staff & all, NEVER mine', () {
      expect(
        SupabaseService.matchesOversightScope(
          scope: allScope,
          ownerUserId: ownerId,
          createdBy: staffId,
          recordUserId: ownerId,
        ),
        isTrue,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: staffScope,
          ownerUserId: ownerId,
          createdBy: staffId,
          recordUserId: ownerId,
        ),
        isTrue,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: mineScope,
          ownerUserId: ownerId,
          createdBy: staffId,
          recordUserId: ownerId,
        ),
        isFalse,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: otherStaffScope,
          ownerUserId: ownerId,
          createdBy: staffId,
          recordUserId: ownerId,
        ),
        isFalse,
      );
    });

    test('Owner invoice (explicit created_by=owner and legacy created_by=null) matches mine & all', () {
      // Explicit created_by == owner
      expect(
        SupabaseService.matchesOversightScope(
          scope: mineScope,
          ownerUserId: ownerId,
          createdBy: ownerId,
          recordUserId: ownerId,
        ),
        isTrue,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: allScope,
          ownerUserId: ownerId,
          createdBy: ownerId,
          recordUserId: ownerId,
        ),
        isTrue,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: staffScope,
          ownerUserId: ownerId,
          createdBy: ownerId,
          recordUserId: ownerId,
        ),
        isFalse,
      );

      // Legacy created_by == null, recordUserId == owner
      expect(
        SupabaseService.matchesOversightScope(
          scope: mineScope,
          ownerUserId: ownerId,
          createdBy: null,
          recordUserId: ownerId,
        ),
        isTrue,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: allScope,
          ownerUserId: ownerId,
          createdBy: null,
          recordUserId: ownerId,
        ),
        isTrue,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: staffScope,
          ownerUserId: ownerId,
          createdBy: null,
          recordUserId: ownerId,
        ),
        isFalse,
      );
    });

    test('Expenses (recordUserId=null) match strictly on createdBy for staff vs owner', () {
      // Staff expense
      expect(
        SupabaseService.matchesOversightScope(
          scope: staffScope,
          ownerUserId: ownerId,
          createdBy: staffId,
          recordUserId: null,
        ),
        isTrue,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: mineScope,
          ownerUserId: ownerId,
          createdBy: staffId,
          recordUserId: null,
        ),
        isFalse,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: allScope,
          ownerUserId: ownerId,
          createdBy: staffId,
          recordUserId: null,
        ),
        isTrue,
      );

      // Owner expense
      expect(
        SupabaseService.matchesOversightScope(
          scope: mineScope,
          ownerUserId: ownerId,
          createdBy: ownerId,
          recordUserId: null,
        ),
        isTrue,
      );
      expect(
        SupabaseService.matchesOversightScope(
          scope: staffScope,
          ownerUserId: ownerId,
          createdBy: ownerId,
          recordUserId: null,
        ),
        isFalse,
      );
    });
  });

  group('OwnerOversightFilterBar Widget & Narrow-Viewport Overflow Tests', () {
    List<WorkspaceMember> makeFiveMembers() => const [
          WorkspaceMember(
            id: 'mem-1',
            userId: 'uid-1',
            businessProfileId: 'biz-1',
            role: 'sales',
            displayRole: 'Sales Representative',
            email: 'ada.okafor@lagostech.ng',
            name: 'Ada Okafor',
            status: 'active',
          ),
          WorkspaceMember(
            id: 'mem-2',
            userId: 'uid-2',
            businessProfileId: 'biz-1',
            role: 'accountant',
            displayRole: 'Accountant',
            email: 'chidi.eze@lagostech.ng',
            name: 'Chidi Eze',
            status: 'active',
          ),
          WorkspaceMember(
            id: 'mem-3',
            userId: 'uid-3',
            businessProfileId: 'biz-1',
            role: 'manager',
            displayRole: 'Manager',
            email: 'amina.bello@lagostech.ng',
            name: 'Amina Bello',
            status: 'active',
          ),
          WorkspaceMember(
            id: 'mem-4',
            userId: 'uid-4',
            businessProfileId: 'biz-1',
            role: 'staff',
            displayRole: 'Staff Member',
            email: 'tunde.balogun@lagostech.ng',
            name: 'Tunde Balogun',
            status: 'active',
          ),
          WorkspaceMember(
            id: 'mem-5',
            userId: 'uid-5',
            businessProfileId: 'biz-1',
            role: 'viewer',
            displayRole: 'Viewer',
            email: 'ngozi.nwachukwu@lagostech.ng',
            name: 'Ngozi Nwachukwu',
            status: 'active',
          ),
        ];

    testWidgets('Renders with zero overflow at 320px width, emits member scope, reset, and consolidate', (tester) async {
      final overflows = <String>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.toString();
        if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
          overflows.add(msg);
        } else {
          prevOnError?.call(details);
        }
      };

      final ownerWs = makeWs('owner', isOwner: true);
      final members = makeFiveMembers();
      OversightScope currentScope = const OversightScope.consolidated(workspaceId: 'biz-1');
      final emittedScopes = <OversightScope>[];
      int consolidateTaps = 0;

      try {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(12),
                  child: OwnerOversightFilterBar(
                    workspace: ownerWs,
                    scope: currentScope,
                    members: members,
                    isLoading: false,
                    isConsolidating: false,
                    resourceLabel: 'invoices',
                    onScopeChanged: (next) {
                      emittedScopes.add(next);
                      setState(() => currentScope = next);
                    },
                    onConsolidate: () => consolidateTaps++,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Oversight'), findsOneWidget);
        expect(find.text('Consolidate'), findsOneWidget);
        expect(find.text('All Team'), findsOneWidget);
        expect(find.text('My Records'), findsOneWidget);
        expect(find.text('Ada Okafor'), findsOneWidget);

        // Scroll horizontally if needed at 320px width and tap first active member chip
        await tester.ensureVisible(find.text('Ada Okafor'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ada Okafor'));
        await tester.pumpAndSettle();

        expect(
          emittedScopes.last,
          equals(
            const OversightScope.member(
              workspaceId: 'biz-1',
              memberId: 'uid-1',
              memberName: 'Ada Okafor',
            ),
          ),
        );
        expect(find.text('Showing Ada Okafor invoices'), findsOneWidget);
        expect(find.text('Reset'), findsOneWidget);

        // Tap Reset to return to All Team
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(
          emittedScopes.last,
          equals(const OversightScope.consolidated(workspaceId: 'biz-1')),
        );
        expect(find.text('Showing Ada Okafor invoices'), findsNothing);

        // Tap Consolidate button
        await tester.tap(find.text('Consolidate'));
        await tester.pumpAndSettle();
        expect(consolidateTaps, 1);

        expect(overflows, isEmpty, reason: 'Unexpected layout overflow at 320px: $overflows');
      } finally {
        FlutterError.onError = prevOnError;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });

    testWidgets('Hides completely for non-owner roles and solo owners without team members', (tester) async {
      final salesWs = makeWs('sales', isOwner: false);
      final ownerWs = makeWs('owner', isOwner: true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                OwnerOversightFilterBar(
                  workspace: salesWs,
                  scope: const OversightScope.consolidated(workspaceId: 'biz-1'),
                  members: makeFiveMembers(),
                  resourceLabel: 'invoices',
                  onScopeChanged: (_) {},
                  onConsolidate: () {},
                ),
                OwnerOversightFilterBar(
                  workspace: ownerWs,
                  scope: const OversightScope.consolidated(workspaceId: 'biz-1'),
                  members: const [],
                  resourceLabel: 'invoices',
                  onScopeChanged: (_) {},
                  onConsolidate: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Oversight'), findsNothing);
      expect(find.text('Consolidate'), findsNothing);
    });
  });
}
