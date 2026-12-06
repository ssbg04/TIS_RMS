import 'package:flutter/material.dart';
import '../../domain/entities/dashboard_models.dart';
import 'date_utils.dart' as pht;

/// Standardized, human-readable representation of a [RecentActivity] item
/// shared across all Activity History views (Audit Trail, Recent Activities,
/// and Dashboard Recent Activity Feed).
class FormattedActivity {
  /// Short, crisp, human-readable title (2–4 words max).
  final String title;

  /// Full, cleanly formatted description preserving LRNs and bullet lists.
  final String details;

  /// Display name of the actor who performed the action.
  final String actor;

  /// Compact entity badge label (e.g. `Student`, `Document`, `User`).
  final String entityLabel;

  /// Whether this activity represents a bulk / batch operation.
  final bool isBulk;

  /// Semantic action color (green Create/Upload/Restore, blue Update/Enroll,
  /// orange Archive/Deactivate, red Delete).
  final Color color;

  /// Semantic icon representing the action.
  final IconData icon;

  /// 12-hour formatted PHT timestamp (e.g. `Sep 25, 2026, 10:45 AM`).
  final String timestamp12H;

  const FormattedActivity({
    required this.title,
    required this.details,
    required this.actor,
    required this.entityLabel,
    required this.isBulk,
    required this.color,
    required this.icon,
    required this.timestamp12H,
  });
}

class ActivityFormatter {
  ActivityFormatter._();

  static const Color _green = Color(0xFF10B981); // Create / Upload / Restore
  static const Color _blue = Color(0xFF3B82F6); // Update / Enroll
  static const Color _orange = Color(0xFFF59E0B); // Archive / Deactivate
  static const Color _red = Color(0xFFEF4444); // Delete / Security Alert

  static final RegExp _pluralCountRegex = RegExp(
    r'\b([2-9]|\d{2,})\s+(?:students?|documents?|files?|records?|users?|enrollments?|items?)(?:\(s\)|\b)',
    caseSensitive: false,
  );

  static FormattedActivity format(RecentActivity item) {
    final act = item.action.trim().toUpperCase();
    final entity = item.entityType.trim().toLowerCase();
    final rawDesc = item.description.trim();
    final descLower = rawDesc.toLowerCase();

    final isBulk = _detectBulk(act, rawDesc, descLower);
    final title = _resolveTitle(act, entity, descLower, isBulk);
    final details = _resolveDetails(
      rawDesc: rawDesc,
      title: title,
      entity: entity,
      entityId: item.entityId,
    );
    final actor = _resolveActor(item);
    final entityLabel = _resolveEntityLabel(entity, descLower);
    final color = _resolveColor(act, entity, descLower);
    final icon = _resolveIcon(act, entity, descLower, isBulk);
    final timestamp12H = pht.formatDateTime12H(item.createdAt);

    return FormattedActivity(
      title: title,
      details: details,
      actor: actor,
      entityLabel: entityLabel,
      isBulk: isBulk,
      color: color,
      icon: icon,
      timestamp12H: timestamp12H,
    );
  }

  static bool _detectBulk(String act, String rawDesc, String descLower) {
    // Single-student OCR import logs contain "via Bulk OCR Import" or
    // "BULK OCR CREATE student ..." — treat those as single unless multi-line
    // or explicitly plural count.
    final isSingleOcrStudent =
        (descLower.startsWith('bulk ocr create student') ||
            descLower.contains('via bulk ocr')) &&
        !rawDesc.contains('\n•') &&
        !_pluralCountRegex.hasMatch(descLower);
    if (isSingleOcrStudent) return false;

    if (act.contains('BULK') || act.contains('BATCH')) return true;
    if (rawDesc.contains('\n•') || rawDesc.contains('\n- ')) return true;
    if (descLower.startsWith('bulk ') ||
        descLower.contains(' bulk ') ||
        descLower.contains('batch print') ||
        descLower.contains('multiple ')) {
      return true;
    }
    if (_pluralCountRegex.hasMatch(descLower)) return true;

    return false;
  }

  static String _resolveTitle(
    String act,
    String entity,
    String descLower,
    bool isBulk,
  ) {
    // ── Security / Auth / Account lifecycle ─────────────────────────
    if (act == 'FAILED_LOGIN' ||
        descLower.contains('failed login') ||
        descLower.contains('lockout')) {
      return 'Failed Login Lockout';
    }
    if (act == 'DELETE_REQUEST' ||
        descLower.contains('deletion email confirmation') ||
        descLower.contains('requested account deletion')) {
      return 'Deletion Requested';
    }
    if (descLower.contains('password reset') ||
        descLower.contains('reset password')) {
      return 'Reset Password';
    }
    if (act.contains('DEACTIVATE') ||
        descLower.contains('deactivat')) {
      return 'Deactivated User';
    }
    if ((act.contains('ACTIVATE') && !act.contains('DEACTIVATE')) ||
        descLower.startsWith('activated user') ||
        descLower.startsWith('reactivated user')) {
      return 'Activated User';
    }
    if (descLower.contains('self-deleted')) {
      return 'Deleted Account';
    }

    // ── Notifications / Reminders ───────────────────────────────────
    if (act == 'NOTIFY' || descLower.contains('reminder')) {
      return descLower.contains('reminder')
          ? 'Sent Reminder'
          : 'Sent Notification';
    }

    // ── Batch Print / Printed History ───────────────────────────────
    if (entity == 'printed_history' || descLower.contains('batch print')) {
      return 'Batch Printed Documents';
    }

    // ── Settings ────────────────────────────────────────────────────
    if (entity.contains('setting') || descLower.contains('setting')) {
      return 'Updated Settings';
    }

    // ── Backup / Restore ────────────────────────────────────────────
    if (entity == 'backup' || act == 'BACKUP') {
      return descLower.contains('restore') ? 'System Restore' : 'System Backup';
    }
    if (entity == 'restore') {
      return 'System Restore';
    }

    // ── Templates ───────────────────────────────────────────────────
    if (entity.contains('template')) {
      if (descLower.contains('version') || descLower.contains('upload')) {
        return 'Uploaded Template';
      }
      if (act.contains('CREATE') || act.contains('ADD')) {
        return 'Added Template';
      }
      if (act.contains('DELETE')) {
        return 'Deleted Template';
      }
      return 'Updated Template';
    }

    // ── Documents ───────────────────────────────────────────────────
    if (entity == 'document' || entity == 'documents') {
      if (isBulk) {
        if (descLower.contains('restor') || act.contains('RESTORE')) {
          return 'Bulk Restored Documents';
        }
        if (descLower.contains('permanently delet')) {
          return 'Bulk Permanently Deleted';
        }
        if (descLower.contains('archiv') || act.contains('ARCHIVE')) {
          return 'Bulk Archived Documents';
        }
        if (act.contains('DELETE') ||
            descLower.contains('recycle bin') ||
            descLower.contains('delet')) {
          return 'Bulk Deleted Documents';
        }
        if (act.contains('UPLOAD') ||
            act.contains('CREATE') ||
            descLower.contains('upload')) {
          return 'Bulk Uploaded Documents';
        }
        return 'Bulk Updated Documents';
      }

      if (descLower.contains('restor') || act.contains('RESTORE')) {
        return descLower.contains('recycle bin')
            ? 'Restored from Recycle Bin'
            : 'Restored Document';
      }
      if (descLower.contains('permanently delet')) {
        return 'Permanently Deleted Document';
      }
      if (descLower.contains('recycle bin')) {
        return 'Moved to Recycle Bin';
      }
      if (descLower.contains('archiv') || act.contains('ARCHIVE')) {
        return 'Archived Document';
      }
      if (act.contains('DELETE') || descLower.contains('delet')) {
        return 'Deleted Document';
      }
      if (descLower.contains('copied') || descLower.contains('copy')) {
        return 'Copied Document';
      }
      if (descLower.contains('verif')) {
        return 'Verified Document';
      }
      if (act.contains('UPLOAD') ||
          act.contains('CREATE') ||
          descLower.contains('upload')) {
        return 'Uploaded Document';
      }
      return 'Updated Document';
    }

    // ── Enrollments ─────────────────────────────────────────────────
    if (entity == 'enrollment' || entity == 'enrollments') {
      if (descLower.contains('import')) {
        return isBulk ? 'Bulk Imported Enrollments' : 'Imported Enrollments';
      }
      if (act.contains('DELETE')) {
        return isBulk ? 'Bulk Deleted Enrollments' : 'Deleted Enrollment';
      }
      if (act.contains('UPDATE')) {
        return isBulk ? 'Bulk Updated Enrollments' : 'Updated Enrollment';
      }
      return isBulk ? 'Bulk Enrolled Students' : 'Enrolled Student';
    }

    // ── Students ────────────────────────────────────────────────────
    if (entity == 'student' || entity == 'students') {
      if (descLower.contains('auto-archiv')) {
        return 'Auto-Archived Students';
      }
      if (isBulk) {
        if (act.contains('DELETE') || descLower.contains('delet')) {
          return 'Bulk Deleted Students';
        }
        if (act.contains('ARCHIVE') || descLower.contains('archiv')) {
          return 'Bulk Archived Students';
        }
        if (act.contains('RESTORE') || descLower.contains('restor')) {
          return 'Bulk Restored Students';
        }
        if (descLower.contains('import') || descLower.contains('csv')) {
          return 'Bulk Imported Students';
        }
        if (descLower.contains('enroll')) {
          return 'Bulk Enrolled Students';
        }
        if (descLower.contains('graduat')) {
          return 'Graduated Students';
        }
        return 'Bulk Updated Students';
      }

      if (act.contains('DELETE') || descLower.contains('deleted student')) {
        return 'Deleted Student';
      }
      if (act.contains('ARCHIVE') || descLower.contains('archiv')) {
        return 'Archived Student';
      }
      if (act.contains('RESTORE') || descLower.contains('restor')) {
        return 'Restored Student';
      }
      if (descLower.contains('enroll') ||
          descLower.startsWith('bulk ocr create')) {
        return 'Enrolled Student';
      }
      if (act.contains('CREATE') || act.contains('ADD')) {
        return 'Added Student';
      }
      return 'Updated Student';
    }

    // ── Users ───────────────────────────────────────────────────────
    if (entity == 'user' || entity == 'users') {
      if (act.contains('CREATE') || act.contains('ADD')) {
        return isBulk ? 'Bulk Added Users' : 'Added User';
      }
      if (act.contains('DELETE')) {
        return isBulk ? 'Bulk Deleted Users' : 'Deleted User';
      }
      return isBulk ? 'Bulk Updated Users' : 'Updated User';
    }

    // ── Generic Fallback ────────────────────────────────────────────
    final entityLabel = _resolveEntityLabel(entity, descLower);
    final pluralEntity = _pluralize(entityLabel);

    if (act.contains('ARCHIVE') || descLower.contains('archiv')) {
      return isBulk ? 'Bulk Archived $pluralEntity' : 'Archived $entityLabel';
    }
    if (act.contains('RESTORE') || descLower.contains('restor')) {
      return isBulk ? 'Bulk Restored $pluralEntity' : 'Restored $entityLabel';
    }
    if (act.contains('DELETE') || act.contains('DROP')) {
      return isBulk ? 'Bulk Deleted $pluralEntity' : 'Deleted $entityLabel';
    }
    if (act.contains('CREATE') || act.contains('ADD')) {
      return isBulk ? 'Bulk Added $pluralEntity' : 'Added $entityLabel';
    }
    if (act.contains('UPDATE') || act.contains('EDIT')) {
      return isBulk ? 'Bulk Updated $pluralEntity' : 'Updated $entityLabel';
    }

    final cleanAction = _titleCase(act.replaceAll('_', ' '));
    return '$cleanAction $entityLabel'.trim();
  }

  static String _resolveDetails({
    required String rawDesc,
    required String title,
    required String entity,
    required int? entityId,
  }) {
    if (rawDesc.isEmpty) {
      final label = _resolveEntityLabel(entity, '');
      return entityId != null ? '$label #$entityId' : '$label activity recorded';
    }

    // Normalize line endings and clean bullet lines without touching LRNs.
    final normalizedLines = rawDesc
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) {
          if (line.startsWith('- ')) {
            return '• ${line.substring(2).trim()}';
          }
          if (line.startsWith('•') && !line.startsWith('• ')) {
            return '• ${line.substring(1).trim()}';
          }
          return line;
        })
        .toList();

    var text = normalizedLines.join('\n');

    // Friendly cleanup for legacy raw log prefixes while preserving full info.
    if (text.startsWith('BULK OCR CREATE student ')) {
      text = 'Enrolled ${text.substring(24).trim()} via Bulk OCR Import';
    } else if (text.startsWith('DELETE student:')) {
      text = text.substring(15).trim();
    } else if (text.startsWith('DELETE student ')) {
      text = text.substring(15).trim();
    } else if (text.startsWith('UPDATE enrollment ')) {
      text = text.replaceFirstMapped(
        RegExp(r'^UPDATE enrollment (\d+) student\b'),
        (m) => 'Enrollment #${m.group(1)} — Student',
      );
    }

    // Avoid repeating the exact title as a redundant prefix (e.g. "Added user: ...")
    // when followed by a colon separator.
    final lowerText = text.toLowerCase();
    final lowerTitle = title.toLowerCase();
    if (lowerText == lowerTitle) {
      final label = _resolveEntityLabel(entity, lowerText);
      return entityId != null ? '$label #$entityId' : text;
    }
    if (lowerText.startsWith('$lowerTitle:')) {
      final remainder = text.substring(title.length + 1).trim();
      if (remainder.isNotEmpty) {
        text = remainder;
      }
    }

    return text;
  }

  static String _resolveActor(RecentActivity item) {
    final performed = item.performedBy?.trim();
    if (performed != null && performed.isNotEmpty) return performed;
    final username = item.username?.trim();
    if (username != null && username.isNotEmpty) return username;
    return 'System';
  }

  static String _resolveEntityLabel(String entity, String descLower) {
    switch (entity) {
      case 'student':
      case 'students':
        return 'Student';
      case 'document':
      case 'documents':
        return 'Document';
      case 'enrollment':
      case 'enrollments':
        return 'Enrollment';
      case 'user':
      case 'users':
        return 'User';
      case 'template':
      case 'template_version':
      case 'templates':
        return 'Template';
      case 'printed_history':
        return 'Print';
      case 'section':
      case 'sections':
        return 'Section';
      case 'settings':
      case 'setting':
        return 'Settings';
      case 'backup':
      case 'restore':
        return 'System';
      default:
        if (entity.isEmpty) {
          if (descLower.contains('student')) return 'Student';
          if (descLower.contains('document')) return 'Document';
          if (descLower.contains('user')) return 'User';
          return 'System';
        }
        return _titleCase(entity.replaceAll('_', ' '));
    }
  }

  static Color _resolveColor(String act, String entity, String descLower) {
    // Red: Delete / Drop / Security lockout / Deletion request
    final isRestore = act.contains('RESTORE') || descLower.contains('restor');
    if (act.contains('DELETE') ||
        act.contains('DROP') ||
        act == 'FAILED_LOGIN' ||
        descLower.contains('failed login') ||
        descLower.contains('lockout') ||
        descLower.contains('permanently deleted') ||
        descLower.contains('self-deleted') ||
        (descLower.contains('recycle bin') && !isRestore)) {
      return _red;
    }

    // Orange: Archive / Deactivate / Inactive
    if (act.contains('ARCHIVE') ||
        act.contains('DEACTIVATE') ||
        act.contains('INACTIVE') ||
        descLower.contains('archiv') ||
        descLower.contains('deactivat')) {
      return _orange;
    }

    // Green: Create / Add / Upload / Restore / Activate / Copy / Import
    if (act.contains('RESTORE') ||
        descLower.contains('restor') ||
        act.contains('UPLOAD') ||
        descLower.contains('upload') ||
        (act.contains('ACTIVATE') && !act.contains('DEACTIVATE')) ||
        descLower.startsWith('activated user') ||
        descLower.contains('copied') ||
        descLower.contains('import')) {
      return _green;
    }

    // Blue: Enroll (single or bulk) / Update / Verify / Notify / Print / Settings
    if (entity == 'enrollment' ||
        descLower.contains('enroll') ||
        act.contains('UPDATE') ||
        act.contains('EDIT') ||
        act == 'NOTIFY' ||
        descLower.contains('verif') ||
        descLower.contains('password reset') ||
        descLower.contains('batch print')) {
      return _blue;
    }

    // Green fallback for CREATE / ADD / BACKUP
    if (act.contains('CREATE') || act.contains('ADD') || act == 'BACKUP') {
      return _green;
    }

    return _blue;
  }

  static IconData _resolveIcon(
    String act,
    String entity,
    String descLower,
    bool isBulk,
  ) {
    if (act == 'FAILED_LOGIN' ||
        descLower.contains('failed login') ||
        descLower.contains('lockout')) {
      return Icons.gpp_bad_outlined;
    }
    if (descLower.contains('password reset') ||
        descLower.contains('reset password')) {
      return Icons.lock_reset_rounded;
    }
    if (act.contains('DEACTIVATE') || descLower.contains('deactivat')) {
      return Icons.person_off_outlined;
    }
    if ((act.contains('ACTIVATE') && !act.contains('DEACTIVATE')) ||
        descLower.startsWith('activated user')) {
      return Icons.check_circle_outline_rounded;
    }
    if (act == 'NOTIFY' || descLower.contains('reminder')) {
      return Icons.notifications_active_outlined;
    }
    if (entity == 'printed_history' || descLower.contains('batch print')) {
      return Icons.print_outlined;
    }
    if (entity.contains('setting')) {
      return Icons.settings_outlined;
    }
    if (descLower.contains('restor') || act.contains('RESTORE')) {
      return Icons.restore_from_trash_rounded;
    }
    if (descLower.contains('archiv') || act.contains('ARCHIVE')) {
      return Icons.archive_outlined;
    }
    if (act.contains('DELETE') ||
        act.contains('DROP') ||
        descLower.contains('recycle bin') ||
        descLower.contains('delet')) {
      if (descLower.contains('permanently delet')) {
        return isBulk
            ? Icons.delete_sweep_outlined
            : Icons.delete_forever_outlined;
      }
      return isBulk
          ? Icons.delete_sweep_outlined
          : Icons.delete_outline_rounded;
    }
    if (descLower.contains('upload') || act.contains('UPLOAD')) {
      return Icons.cloud_upload_outlined;
    }
    if (descLower.contains('copied') || descLower.contains('copy')) {
      return Icons.content_copy_rounded;
    }
    if (descLower.contains('verif')) {
      return Icons.verified_outlined;
    }
    if (entity == 'enrollment' || descLower.contains('enroll')) {
      return Icons.school_outlined;
    }
    if (act.contains('CREATE') || act.contains('ADD')) {
      if (entity == 'student' || entity == 'user') {
        return Icons.person_add_alt_1_outlined;
      }
      return Icons.add_circle_outline_rounded;
    }
    if (act.contains('UPDATE') || act.contains('EDIT')) {
      return isBulk ? Icons.fact_check_outlined : Icons.edit_note_rounded;
    }
    return Icons.history_rounded;
  }

  static String _titleCase(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return '';
    return trimmed
        .split(RegExp(r'\s+'))
        .map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
  }

  static String _pluralize(String label) {
    if (label.isEmpty) return 'Records';
    if (label.endsWith('s')) return label;
    return '${label}s';
  }
}
