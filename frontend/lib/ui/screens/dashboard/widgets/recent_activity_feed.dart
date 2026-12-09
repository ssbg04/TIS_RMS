import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/activity_formatter.dart';
import '../../../providers/dashboard_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../documents/widgets/student_profile_modal.dart';
import '../../../shared/modals/view_activity_modal.dart';
import '../recent_activities_screen.dart';
import '../../../../domain/entities/dashboard_models.dart';

/// Simplified Recent Operational Activity Feed (Priority 4).
/// Displays recent document & student actions with human-readable format
/// and direct one-click links to student targets.
class RecentActivityFeed extends ConsumerWidget {
  const RecentActivityFeed({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardSurface = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final hairlineColor =
        isDark ? const Color(0xFF38383A) : const Color(0xFFDCDCE0);
    final primaryLabel = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final secondaryLabel =
        isDark ? const Color(0xFF98989D) : const Color(0xFF6E6E73);
    final tertiaryLabel = const Color(0xFF8E8E93);
    final accentGreen =
        isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

    final user = ref.watch(authProvider).value;
    final userRole = user?.role ?? 'teacher';

    final dashboardAsync = ref.watch(dashboardDataProvider);
    final activities =
        dashboardAsync.asData?.value.recentActivities.activities ?? [];
    final displayedActivities = activities.take(5).toList();

    return Container(
      decoration: BoxDecoration(
        color: cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hairlineColor,
          width: 0.5,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header ──
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: accentGreen.withValues(alpha: isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(7.5),
                    ),
                    child: Icon(
                      Icons.history_rounded,
                      color: accentGreen,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Recent Activity',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: primaryLabel,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Operational document & student audit trail',
                          style: TextStyle(
                            fontSize: 12,
                            letterSpacing: -0.1,
                            color: secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const RecentActivitiesScreen(),
                        ),
                      );
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: accentGreen,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Full History',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.1,
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(Icons.chevron_right_rounded, size: 16),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 0.5, color: hairlineColor),

            // ── Activity List ──
            if (displayedActivities.isEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
                child: Center(
                  child: Column(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          Icons.inbox_outlined,
                          size: 19,
                          color: secondaryLabel,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No recent activity recorded',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.1,
                          color: secondaryLabel,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              SelectionArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (int i = 0; i < displayedActivities.length; i++) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 54, right: 16),
                            child: Container(
                              height: 0.5,
                              color: hairlineColor,
                            ),
                          ),
                        _buildActivityItem(
                          context: context,
                          activity: displayedActivities[i],
                          userRole: userRole,
                          isDark: isDark,
                          primaryLabel: primaryLabel,
                          secondaryLabel: secondaryLabel,
                          tertiaryLabel: tertiaryLabel,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityItem({
    required BuildContext context,
    required RecentActivity activity,
    required String userRole,
    required bool isDark,
    required Color primaryLabel,
    required Color secondaryLabel,
    required Color tertiaryLabel,
  }) {
    final formatted = ActivityFormatter.format(activity);
    final isStudentTarget =
        activity.entityType.toLowerCase() == 'student' &&
        activity.entityId != null &&
        !formatted.isBulk;

    return Semantics(
      button: true,
      onTapHint:
          isStudentTarget ? 'open student profile' : 'view activity details',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (isStudentTarget) {
              showStudentProfileModal(
                context,
                studentId: activity.entityId!,
                userRole: userRole,
                hideEnrollmentActions: true,
              );
            } else {
              ViewActivityModal.show(
                context: context,
                title: formatted.title,
                description: formatted.details,
                date: formatted.timestamp12H,
                performedBy: formatted.actor,
                action: activity.action,
                actionColor: formatted.color,
                icon: formatted.icon,
                entityType: activity.entityType,
                entityId: activity.entityId?.toString(),
                rawLog: activity.description,
              );
            }
          },
          hoverColor: isDark
              ? Colors.white.withValues(alpha: 0.04)
              : Colors.black.withValues(alpha: 0.025),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 28x28 rounded-square tinted action icon badge
                Container(
                  width: 28,
                  height: 28,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    color: formatted.color.withValues(
                      alpha: isDark ? 0.22 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(7.5),
                  ),
                  child: Icon(
                    formatted.icon,
                    size: 15,
                    color: formatted.color,
                  ),
                ),
                const SizedBox(width: 10),

                // Title, details, and footer
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Line 1: Short bold title + compact entity/bulk pills
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            formatted.title,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.15,
                              color: primaryLabel,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.black.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              formatted.entityLabel,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.05,
                                color: secondaryLabel,
                              ),
                            ),
                          ),
                          if (formatted.isBulk)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: formatted.color.withValues(
                                  alpha: isDark ? 0.22 : 0.12,
                                ),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                'Bulk',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.05,
                                  color: formatted.color,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      // Line 2+: Detailed description (up to 3 lines; full view on tap)
                      Text(
                        formatted.details,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.38,
                          letterSpacing: -0.05,
                          color: secondaryLabel,
                        ),
                      ),
                      const SizedBox(height: 5),
                      // Footer line: Actor + 12H formatted timestamp
                      Row(
                        children: [
                          Icon(
                            Icons.person_outline_rounded,
                            size: 12.5,
                            color: tertiaryLabel,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Action by: ${formatted.actor}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: tertiaryLabel,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatted.timestamp12H,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: tertiaryLabel,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: tertiaryLabel.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
