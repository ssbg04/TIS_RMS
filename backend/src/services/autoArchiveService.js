const db = require('../config/db');

const logActivity = (userId, action, entityType, entityId, description) => {
    try {
        let uid = userId;
        const userCheck = uid ? db.prepare("SELECT id FROM users WHERE id = ?").get(uid) : null;
        if (!userCheck) {
            const anyUser = db.prepare("SELECT id FROM users LIMIT 1").get();
            uid = anyUser ? anyUser.id : null;
        }
        db.prepare(`
            INSERT INTO activity_log (user_id, action, entity_type, entity_id, description)
            VALUES (?, ?, ?, ?, ?)
        `).run(uid, action, entityType, entityId, description);
    } catch (err) {
        console.error('[autoArchiveService] logActivity error:', err.message);
    }
};

/**
 * Checks the active academic year start_date.
 * If not set or no active year, does not run auto-archive.
 * Grace period (in days) is fetched from system_settings ('enrollment_grace_period_days', default 30).
 * If today >= (start_date + grace_period_days):
 *   ONLY targets students with status = 'Enrolled' (never touches Graduated, Transferred, Dropped, or Inactive).
 *   Checks which of these 'Enrolled' students do NOT have an enrollment record in the active academic year.
 *   Updates their status to 'Inactive'.
 *   Archives their active documents (status = 'Archived').
 *   Logs the activity to activity_log.
 */
const checkAndRunAutoArchive = (userId = 1) => {
    try {
        const enabledRow = db.prepare("SELECT value FROM system_settings WHERE key = 'auto_archive_enabled'").get();
        if (enabledRow?.value === 'false') {
            return { executed: false, reason: 'Automatic archiving is disabled in system settings.' };
        }

        const activeYear = db.prepare("SELECT * FROM academic_years WHERE status = 'active' LIMIT 1").get();
        if (!activeYear) {
            return { executed: false, reason: 'No active academic year found.' };
        }

        let scheduleDesc = '';
        // Check if an explicit auto_archive_datetime is set in system_settings
        const dtRow = db.prepare("SELECT value FROM system_settings WHERE key = 'auto_archive_datetime'").get();
        if (dtRow?.value && dtRow.value.trim().length > 0) {
            const scheduledDt = new Date(dtRow.value);
            if (!isNaN(scheduledDt.getTime())) {
                const now = new Date();
                if (now < scheduledDt) {
                    return {
                        executed: false,
                        reason: `Auto-archive scheduled date and time (${dtRow.value}) has not been reached yet.`
                    };
                }
                scheduleDesc = `scheduled cutoff (${dtRow.value})`;
            }
        }

        if (!scheduleDesc) {
            if (!activeYear.start_date) {
                return {
                    executed: false,
                    reason: 'Active academic year has no start_date configured.'
                };
            }
            // Fetch grace period days from system_settings (defaults to 30 days)
            const graceRow = db.prepare("SELECT value FROM system_settings WHERE key = 'enrollment_grace_period_days'").get();
            const graceDays = Math.max(1, parseInt(graceRow?.value || '30', 10));

            // Calculate cutoff date: start_date + graceDays
            const startDate = new Date(activeYear.start_date + 'T00:00:00');
            if (isNaN(startDate.getTime())) {
                return { executed: false, reason: 'Invalid start_date format in active academic year.' };
            }

            const cutoffDate = new Date(startDate);
            cutoffDate.setDate(cutoffDate.getDate() + graceDays);
            const cutoffDateStr = cutoffDate.toISOString().slice(0, 10);

            const todayStr = new Date().toISOString().slice(0, 10);
            if (todayStr < cutoffDateStr) {
                return {
                    executed: false,
                    reason: `Enrollment grace period (${graceDays} days) from academic year start (${activeYear.start_date}) has not been reached yet. Cutoff date is ${cutoffDateStr} (today: ${todayStr}).`
                };
            }
            scheduleDesc = `${graceDays}-day grace period`;
        }

        // STRICT REQUIREMENT: ONLY TARGET STUDENTS WITH status = 'Enrolled'
        // Never alters students who are already Graduated, Transferred, Dropped, or Inactive.
        const unEnrolledStudents = db.prepare(`
            SELECT DISTINCT s.id, s.lrn, s.first_name, s.last_name
            FROM students s
            WHERE s.status = 'Enrolled'
              AND s.id NOT IN (
                  SELECT student_id FROM enrollments WHERE academic_year_id = ?
              )
            ORDER BY s.last_name ASC, s.first_name ASC, s.id ASC
        `).all(activeYear.id);

        if (unEnrolledStudents.length === 0) {
            return {
                executed: true,
                archivedCount: 0,
                message: `All enrolled students are registered in active academic year ${activeYear.year_range}. No students auto-archived.`
            };
        }

        const updateStudentStatus = db.prepare("UPDATE students SET status = 'Inactive' WHERE id = ?");
        const archiveStudentDocs = db.prepare(`
            UPDATE documents
            SET status = 'Archived'
            WHERE student_id = ? AND deleted_at IS NULL AND status != 'Archived'
        `);

        const archivedDetails = [];
        let totalDocsArchived = 0;

        db.transaction(() => {
            for (const st of unEnrolledStudents) {
                updateStudentStatus.run(st.id);
                const docRes = archiveStudentDocs.run(st.id);
                const docsArchived = docRes?.changes || 0;
                totalDocsArchived += docsArchived;
                archivedDetails.push({ ...st, docsArchived });
            }
        })();

        const formatStudentLine = (st) => {
            const last = (st.last_name || '').trim().toUpperCase();
            const first = (st.first_name || '').trim().toUpperCase();
            const fullName = last && first ? `${last}, ${first}` : (last || first || `STUDENT #${st.id}`);
            const lrnPart = st.lrn ? `LRN: ${st.lrn}` : 'LRN: N/A';
            const docPart = st.docsArchived > 0 ? ` — ${st.docsArchived} document(s) archived` : '';
            return `• ${fullName} (${lrnPart})${docPart}`;
        };

        const docSummary = totalDocsArchived > 0 ? `, ${totalDocsArchived} document(s) archived` : '';
        const logDescription = [
            `Auto-archived ${unEnrolledStudents.length} inactive student(s) (AY ${activeYear.year_range}, ${scheduleDesc}${docSummary}):`,
            ...archivedDetails.map(formatStudentLine)
        ].join('\n');

        logActivity(
            userId,
            'ARCHIVE',
            'student',
            null,
            logDescription
        );

        return {
            executed: true,
            archivedCount: unEnrolledStudents.length,
            message: `Successfully auto-archived ${unEnrolledStudents.length} student(s) to 'Inactive'.`
        };
    } catch (err) {
        console.error('[autoArchiveService] checkAndRunAutoArchive error:', err);
        return { executed: false, error: err.message };
    }
};

let archiveTimer = null;

const scheduleAutoArchiveTimer = () => {
    try {
        if (archiveTimer) {
            clearTimeout(archiveTimer);
            archiveTimer = null;
        }

        const enabledRow = db.prepare("SELECT value FROM system_settings WHERE key = 'auto_archive_enabled'").get();
        if (enabledRow?.value === 'false') {
            console.log('[autoArchiveService] Auto-archiving is disabled in system settings. Timer not scheduled.');
            return;
        }

        const dtRow = db.prepare("SELECT value FROM system_settings WHERE key = 'auto_archive_datetime'").get();
        if (dtRow?.value && dtRow.value.trim().length > 0) {
            const scheduledDt = new Date(dtRow.value);
            if (!isNaN(scheduledDt.getTime())) {
                const now = Date.now();
                const diff = scheduledDt.getTime() - now;
                if (diff > 0 && diff < 2147483647) {
                    console.log(`[autoArchiveService] Precision timer set: auto-archiving will execute in ${Math.round(diff / 1000)}s (${scheduledDt.toLocaleString()})`);
                    archiveTimer = setTimeout(() => {
                        console.log('[autoArchiveService] Scheduled time arrived! Executing auto-archive check...');
                        checkAndRunAutoArchive(1);
                    }, diff);
                } else if (diff <= 0) {
                    console.log(`[autoArchiveService] Scheduled cutoff (${scheduledDt.toLocaleString()}) is now or in past, checking auto-archive immediately.`);
                    checkAndRunAutoArchive(1);
                }
            }
        }
    } catch (err) {
        console.error('[autoArchiveService] scheduleAutoArchiveTimer error:', err.message);
    }
};

module.exports = {
    checkAndRunAutoArchive,
    scheduleAutoArchiveTimer
};
