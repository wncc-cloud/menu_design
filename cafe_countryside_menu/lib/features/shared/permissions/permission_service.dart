import '../../../core/constants/app_constants.dart';
import '../models/admin_model.dart';

// Single source of truth for role-based permissions (per plan.md).
// Used everywhere — do not duplicate permission logic in widgets.
class PermissionService {
  final AdminModel admin;
  const PermissionService(this.admin);

  bool get canManageSections => _ownerOrManager;
  bool get canManageItems => _ownerOrManager;
  bool get canManagePrices => _ownerOrManager;
  bool get canManageTimings => _ownerOrManager;
  bool get canPublish => _ownerOrManager;
  // Phase 1: promotions / first-load pop-up are customer-facing ad space.
  bool get canManagePromotions => _ownerOrManager;
  bool get canManageBusinessSettings => admin.role == AdminRole.owner;
  // Matches the clientLogs delete rule (owner/manager).
  bool get canDeleteBugLogs => _ownerOrManager;
  bool get canManageAdmins => admin.role == AdminRole.owner;
  // Phase 1b: the Team screen, the Activity history and restoring a menu
  // recovery point are owner-only (plan/phase1b.md D2).
  bool get canViewActivity => admin.role == AdminRole.owner;
  bool get canRestoreMenu => admin.role == AdminRole.owner;

  /// Deleting old recovery points is limited to ONE account (the rules are the
  /// real lock: isRecoveryAdmin() in firestore.rules). This only shows the button.
  bool canDeleteRecoveryPoints(String? signedInEmail) =>
      admin.role == AdminRole.owner && (signedInEmail ?? '').toLowerCase() == kRecoveryDeleterEmail;
  // All roles (owner, manager, staff) can toggle item availability.
  bool get canToggleAvailability => true;

  bool get _ownerOrManager =>
      admin.role == AdminRole.owner || admin.role == AdminRole.manager;
}
