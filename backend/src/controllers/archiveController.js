const db = require('../config/db');
const path = require('path');
const fs = require('fs');

const logActivity = (userId, action, entityType, entityId, description) => {
    if (!userId) return;
    try {
        db.prepare(`
            INSERT INTO activity_log (user_id, action, entity_type, entity_id, description) VALUES (?, ?, ?, ?, ?)
        `).run(userId, action, entityType, entityId, description);
    } catch (err) {
        console.error('logActivity error:', err.message);
    }
};

// ── Helper: format file size in human-readable string ─────────────────────────
const formatBytes = (bytes) => {
    if (bytes === null || bytes === undefined || isNaN(bytes) || bytes < 0) return 'Unknown';
    if (bytes === 0) return '0 B';
    const k = 1024;
    const sizes = ['B', 'KB', 'MB', 'GB'];
    const i = Math.floor(Math.log(bytes) / Math.log(k));
    return parseFloat((bytes / Math.pow(k, i)).toFixed(1)) + ' ' + sizes[i];
};

const getDocSize = (d) => {
    if (d.file_size !== null && d.file_size !== undefined && d.file_size > 0) {
        return d.file_size;
    }
    if (d.file_path && fs.existsSync(d.file_path)) {
        try {
            const stat = fs.statSync(d.file_path);
            return stat.size;
        } catch (_) {}
    }
    return null;
};


exports.getArchivedStudents = (req, res) => {
    const {
        search = '',
        page = 1,
        limit = 10,
        status = 'All Statuses',
    } = req.query;

    const pageNum = Math.max(1, parseInt(page));
    const limitNum = Math.min(100, Math.max(1, parseInt(limit)));
    const offset = (pageNum - 1) * limitNum;

    const isTeacher = req.user?.role?.toLowerCase() === 'teacher';
    const teacherId = req.user?.id;

    try {
        const conditions = [];
        const params = [];

        // Base condition: only archived statuses
        if (status === 'All Statuses' || !status) {
            conditions.push(`s.status IN ('Graduated', 'Transferred', 'Dropped', 'Inactive')`);
        } else {
            conditions.push(`s.status = ?`);
            params.push(status);
        }

        if (search.trim()) {
            const like = `%${search.trim().split('').join('%')}%`;
            conditions.push(`(s.lrn LIKE ? OR s.first_name LIKE ? OR s.last_name LIKE ? OR s.middle_name LIKE ?)`);
            params.push(like, like, like, like);
        }

        // ---- Teacher section scoping ----
        const teacherJoin = isTeacher
            ? `JOIN enrollments e_teacher ON e_teacher.student_id = s.id
               AND e_teacher.id = (
                   SELECT e2.id FROM enrollments e2
                   JOIN academic_years ay ON e2.academic_year_id = ay.id
                   WHERE e2.student_id = s.id
                   ORDER BY e2.grade_level DESC, ay.year_range DESC, e2.id DESC LIMIT 1
               )
               JOIN teacher_sections ts ON ts.section_id = e_teacher.section_id AND ts.teacher_id = ?`
            : '';
        if (isTeacher) params.unshift(teacherId);

        const whereClause = conditions.length ? `WHERE ${conditions.join(' AND ')}` : '';

        // Count query
        const countSql = `
            SELECT COUNT(DISTINCT s.id) as total
            FROM students s
            ${teacherJoin}
            ${whereClause}
        `;
        const total = db.prepare(countSql).get(params).total;

        // Fetch query
        const fetchSql = `
            SELECT DISTINCT
                s.id, s.lrn, s.first_name, s.middle_name, s.last_name, s.extension, 
                s.status, s.created_at,
                date(s.created_at) as archivedDate,
                CASE 
                    WHEN s.status = 'Graduated' THEN date(s.created_at, '+5 years')
                    WHEN s.status = 'Transferred' THEN date(s.created_at, '+5 years')
                    WHEN s.status = 'Dropped' THEN date(s.created_at, '+3 years')
                    ELSE date(s.created_at, '+5 years')
                END as expiryDate
            FROM students s
            ${teacherJoin}
            ${whereClause}
            ORDER BY s.last_name ASC, s.first_name ASC
            LIMIT ? OFFSET ?
        `;

        const students = db.prepare(fetchSql).all([...params, limitNum, offset]);

        const currentDate = new Date().toISOString().split('T')[0];

        const archives = students.map(student => {
            const nameParts = [student.last_name + ',', student.first_name];
            if (student.middle_name) nameParts.push(student.middle_name.charAt(0) + '.');
            if (student.extension) nameParts.push(student.extension);

            const isExpired = student.expiryDate < currentDate;

            return {
                id: student.id,
                lrn: student.lrn,
                name: nameParts.join(' '),
                status: student.status,
                archivedDate: student.archivedDate,
                expiryDate: student.expiryDate,
                isExpired: isExpired
            };
        });

        res.json({
            archives,
            pagination: {
                total,
                page: pageNum,
                limit: limitNum,
                totalPages: Math.ceil(total / limitNum),
            },
        });
    } catch (error) {
        console.error('getArchivedStudents error:', error);
        res.status(500).json({ message: 'Failed to fetch archives', error: error.message });
    }
};

exports.restoreArchive = (req, res) => {
    const { id } = req.params;

    const existing = db.prepare('SELECT id, first_name, last_name, lrn, status FROM students WHERE id = ?').get(id);
    if (!existing) return res.status(404).json({ message: 'Student not found.' });

    try {
        db.transaction(() => {
            // Restore student status to Enrolled
            db.prepare("UPDATE students SET status = 'Enrolled' WHERE id = ?").run(id);

            // Restore documents from Archived to Completed (assuming if they had an archive, they were completed, or just set to Completed)
            db.prepare("UPDATE documents SET status = 'Completed', retention_date = NULL WHERE student_id = ? AND status = 'Archived'").run(id);
        })();

        const fullName = [existing.first_name, existing.last_name].filter(Boolean).join(' ') || `Student #${existing.id}`;
        logActivity(
            req.user?.id,
            'UPDATE',
            'student',
            existing.id,
            `Restored archived student ${fullName} (LRN: ${existing.lrn}) from "${existing.status}" to "Enrolled"`
        );

        res.json({ message: 'Record restored to active successfully' });
    } catch (error) {
        console.error('restoreArchive error:', error);
        res.status(500).json({ message: 'Failed to restore record', error: error.message });
    }
};

// ============================================================
// GET /api/archives/documents — paginated archived docs
// Includes:
//   • All documents (deleted_at IS NULL) from Graduated/Transferred/Dropped/Inactive students
//   • All documents with status = 'Archived' from Enrolled students
// ============================================================
exports.getArchivedDocuments = (req, res) => {
    const {
        search = '',
        page = 1,
        limit = 20,
        status = 'All Statuses',   // filter by student status
        documentType = '',
        gradeLevel = '',
        schoolYear = '',
        studentId = '',
    } = req.query;

    const pageNum = Math.max(1, parseInt(page));
    const limitNum = Math.min(100, Math.max(1, parseInt(limit)));
    const offset = (pageNum - 1) * limitNum;

    const isTeacher = req.user?.role?.toLowerCase() === 'teacher';
    const teacherId = req.user?.id;

    try {
        const conditions = [];
        const params = [];

        // Core filter: non-enrolled student docs OR archived-status docs
        if (status && status !== 'All Statuses') {
            // Specific student status filter
            conditions.push(`s.status = ?`);
            params.push(status);
            conditions.push(`d.deleted_at IS NULL`);
        } else {
            // Default: non-enrolled docs OR explicitly Archived docs
            conditions.push(`(
                (s.status IN ('Graduated','Transferred','Dropped','Inactive') AND d.deleted_at IS NULL)
                OR
                (s.status = 'Enrolled' AND d.status = 'Archived' AND d.deleted_at IS NULL)
            )`);
        }

        if (search.trim()) {
            const like = `%${search.trim().split('').join('%')}%`;
            conditions.push(`(s.lrn LIKE ? OR s.first_name LIKE ? OR s.last_name LIKE ? OR d.file_name LIKE ?)`);
            params.push(like, like, like, like);
        }

        if (documentType.trim() && documentType !== 'All Types') {
            const types = documentType.split(',').map(t => t.trim()).filter(t => t);
            if (types.length > 0) {
                const typeConditions = [];
                for (const t of types) {
                    if (t === 'All JHS' || t === 'All JHS Requirements') {
                        typeConditions.push(`dr.category = 'JHS'`);
                    } else if (t === 'All SHS' || t === 'All SHS Requirements') {
                        typeConditions.push(`dr.category = 'SHS'`);
                    } else {
                        const cleanT = t.replace(/^(JHS|SHS)\s*-\s*/i, '').trim();
                        typeConditions.push(`(
                            d.document_type = ? 
                            OR dr.name = ? 
                            OR d.document_type = ? 
                            OR d.document_type = ? 
                            OR dr.name = ?
                        )`);
                        params.push(t, t, `JHS - ${cleanT}`, `SHS - ${cleanT}`, cleanT);
                    }
                }
                conditions.push(`(${typeConditions.join(' OR ')})`);
            }
        }

        if (gradeLevel.trim()) {
            conditions.push(`e.grade_level = ?`);
            params.push(gradeLevel.trim());
        }

        if (schoolYear.trim()) {
            conditions.push(`ay.year_range = ?`);
            params.push(schoolYear.trim());
        }

        if (studentId.trim()) {
            conditions.push(`d.student_id = ?`);
            params.push(studentId.trim());
        }

        const teacherJoin = isTeacher
            ? `JOIN teacher_sections ts ON e.section_id = ts.section_id AND ts.teacher_id = ?`
            : '';
        if (isTeacher) params.unshift(teacherId);

        const whereClause = conditions.length ? `WHERE ${conditions.join(' AND ')}` : '';

        const joins = `
            LEFT JOIN students s ON d.student_id = s.id
            LEFT JOIN enrollments e ON e.student_id = s.id
                AND e.id = (
                    SELECT e2.id FROM enrollments e2
                    JOIN academic_years ay_inner ON e2.academic_year_id = ay_inner.id
                    WHERE e2.student_id = s.id
                    ORDER BY ay_inner.year_range DESC, e2.grade_level DESC, e2.id DESC LIMIT 1
                )
            ${teacherJoin}
            LEFT JOIN academic_years ay ON e.academic_year_id = ay.id
            LEFT JOIN document_requirements dr ON d.requirement_id = dr.id
        `;

        const total = db.prepare(`
            SELECT COUNT(DISTINCT d.id) as total FROM documents d ${joins} ${whereClause}
        `).get(params).total;

        const rows = db.prepare(`
            SELECT DISTINCT
                d.id, d.student_id, d.requirement_id, d.file_name, d.document_type, d.status,
                d.created_at, d.file_path, d.uploaded_by, d.file_size,
                s.lrn as student_lrn,
                s.status as student_status,
                s.first_name || ' ' || s.last_name as student_name,
                TRIM(COALESCE(u.first_name, '') || ' ' || COALESCE(u.last_name, '')) as uploaded_by_name,
                u.username as uploaded_by_username
            FROM documents d
            LEFT JOIN users u ON d.uploaded_by = u.id
            ${joins}
            ${whereClause}
            ORDER BY d.created_at DESC
            LIMIT ? OFFSET ?
        `).all([...params, limitNum, offset]);

        const documents = rows.map(d => {
            const rawSize = getDocSize(d);
            const uploaderName = d.uploaded_by_name && d.uploaded_by_name.trim().length > 0
                ? d.uploaded_by_name.trim()
                : (d.uploaded_by_username || (d.uploaded_by ? `User #${d.uploaded_by}` : null));
            return {
                id: d.id,
                studentId: d.student_id,
                requirementId: d.requirement_id,
                fileName: d.file_name,
                documentType: d.document_type,
                status: d.status,
                createdAt: d.created_at,
                studentLrn: d.student_lrn,
                studentName: d.student_name,
                studentStatus: d.student_status,
                uploadedBy: d.uploaded_by,
                uploadedByName: uploaderName,
                fileSize: rawSize,
                size: rawSize !== null ? formatBytes(rawSize) : 'Unknown',
                filePath: d.file_path,
            };
        });

        res.json({
            documents,
            pagination: {
                total,
                page: pageNum,
                limit: limitNum,
                totalPages: Math.ceil(total / limitNum),
            },
        });
    } catch (error) {
        console.error('getArchivedDocuments error:', error);
        res.status(500).json({ message: 'Failed to fetch archived documents', error: error.message });
    }
};

// ============================================================
// GET /api/archives/student-folders — student folder list
// Returns folder records for non-enrolled (Graduated/Transferred/Dropped) students
// ============================================================
exports.getArchivedStudentFolders = (req, res) => {
    const { search = '', status = 'All Statuses' } = req.query;
    const isTeacher = req.user?.role?.toLowerCase() === 'teacher';
    const teacherId = req.user?.id;

    try {
        const conditions = [];
        const params = [];

        if (status && status !== 'All Statuses') {
            conditions.push(`s.status = ?`);
            params.push(status);
        } else {
            conditions.push(`s.status IN ('Graduated','Transferred','Dropped','Inactive')`);
        }

        if (search.trim()) {
            const like = `%${search.trim().split('').join('%')}%`;
            conditions.push(`(s.lrn LIKE ? OR s.first_name LIKE ? OR s.last_name LIKE ?)`);
            params.push(like, like, like);
        }

        let teacherJoinSql = '';
        if (isTeacher) {
            teacherJoinSql = `JOIN enrollments e_teacher ON e_teacher.student_id = f.student_id
                AND e_teacher.id = (
                    SELECT e2.id FROM enrollments e2
                    JOIN academic_years ay ON e2.academic_year_id = ay.id
                    WHERE e2.student_id = f.student_id
                    ORDER BY e2.grade_level DESC, ay.year_range DESC, e2.id DESC LIMIT 1
                )
                JOIN teacher_sections ts ON ts.section_id = e_teacher.section_id AND ts.teacher_id = ?`;
            params.unshift(teacherId);
        }

        const whereClause = `WHERE ${conditions.join(' AND ')}`;

        const rows = db.prepare(`
            SELECT DISTINCT
                f.id, f.name, f.student_id, f.category, f.created_at,
                s.lrn, s.first_name, s.last_name, s.status as student_status,
                (SELECT COUNT(*) FROM documents d
                 WHERE d.student_id = f.student_id AND d.deleted_at IS NULL) as document_count
            FROM document_folders f
            ${teacherJoinSql}
            JOIN students s ON f.student_id = s.id
            ${whereClause}
            AND f.category = 'root'
            ORDER BY s.last_name ASC, s.first_name ASC
        `).all(params);

        res.json(rows.map(r => ({
            id: r.id,
            name: r.name,
            student_id: r.student_id,
            category: r.category,
            created_at: r.created_at,
            lrn: r.lrn,
            first_name: r.first_name,
            last_name: r.last_name,
            student_status: r.student_status,
            document_count: r.document_count,
        })));
    } catch (error) {
        console.error('getArchivedStudentFolders error:', error);
        res.status(500).json({ message: 'Failed to fetch archived student folders', error: error.message });
    }
};
