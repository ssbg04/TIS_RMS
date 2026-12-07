const db = require('../config/db');
const bcrypt = require('bcrypt');
const crypto = require('crypto');
const os = require('os');
const { createNotification } = require('./notificationController');
const {
    sendPasswordResetLink,
    sendTeacherAttentionReminder,
    sendAccountCreatedEmail,
    sendAccountStatusEmail,
} = require('../services/emailService');
const { getDetectedTunnelUrl } = require('../services/tunnelService');
const { validateEmailMEV } = require('../services/emailVerifier');
const getMEV = () => validateEmailMEV;
const getQEV = getMEV;


// ── Base URL Helper (Auto-detects Tunnel vs LAN IP vs Domain) ────────────────
const getBestServerBaseUrl = (req) => {
    // 1. Explicit environment public URLs (PUBLIC_URL, APP_URL, CLOUDFLARE_TUNNEL_PUBLIC_URL)
    const envPublicUrl = process.env.APP_URL || process.env.CLOUDFLARE_TUNNEL_PUBLIC_URL || process.env.PUBLIC_URL;
    if (envPublicUrl && envPublicUrl.trim()) {
        return envPublicUrl.trim().replace(/\/api\/?$/, '').replace(/\/+$/, '');
    }

    // 2. If live Cloudflare Tunnel is connected and detected
    const activeTunnelUrl = getDetectedTunnelUrl();
    if (activeTunnelUrl) {
        return activeTunnelUrl;
    }

    const forwardedProto = req.headers['x-forwarded-proto'];
    const forwardedHost = req.headers['x-forwarded-host'];
    const proto = forwardedProto || req.protocol || 'http';
    const host = forwardedHost || req.get('host') || `localhost:${process.env.PORT || 18484}`;

    // 3. Helper to detect private LAN/localhost IPs
    const isPrivateOrLocal = (h) => {
        if (!h) return true;
        const cleanHost = h.split(':')[0].toLowerCase();
        return (
            cleanHost === 'localhost' ||
            cleanHost === '127.0.0.1' ||
            cleanHost.startsWith('192.168.') ||
            cleanHost.startsWith('10.') ||
            cleanHost.startsWith('172.16.') ||
            cleanHost.startsWith('172.17.') ||
            cleanHost.startsWith('172.18.') ||
            cleanHost.startsWith('172.19.') ||
            cleanHost.startsWith('172.20.') ||
            cleanHost.startsWith('172.21.') ||
            cleanHost.startsWith('172.22.') ||
            cleanHost.startsWith('172.23.') ||
            cleanHost.startsWith('172.24.') ||
            cleanHost.startsWith('172.25.') ||
            cleanHost.startsWith('172.26.') ||
            cleanHost.startsWith('172.27.') ||
            cleanHost.startsWith('172.28.') ||
            cleanHost.startsWith('172.29.') ||
            cleanHost.startsWith('172.30.') ||
            cleanHost.startsWith('172.31.')
        );
    };

    // 4. If caller is connecting via a public domain name
    if (!isPrivateOrLocal(host)) {
        return `${proto}://${host}`;
    }

    // 5. If caller is on LAN (e.g. 192.168.x.x) and no public domain is configured
    if (!host.startsWith('localhost') && !host.startsWith('127.0.0.1')) {
        return `${proto}://${host}`;
    }

    // 6. Fallback: Automatically detect primary local IPv4 address of this server on the LAN
    const port = process.env.PORT || 18484;
    const interfaces = os.networkInterfaces();
    for (const name of Object.keys(interfaces)) {
        for (const iface of interfaces[name]) {
            if (iface.family === 'IPv4' && !iface.internal) {
                return `http://${iface.address}:${port}`;
            }
        }
    }

    // 7. Ultimate fallback
    return `${proto}://${host}`;
};

// ── Helpers ──────────────────────────────────────────────────────────────────
const logActivity = (userId, action, entityType, entityId, description) => {
    try {
        db.prepare('INSERT INTO activity_log (user_id,action,entity_type,entity_id,description) VALUES (?,?,?,?,?)')
            .run(userId ?? null, action, entityType, entityId ?? null, description);
    } catch (err) { console.error('logActivity error:', err.message); }
};

const logUserHistory = (performedBy, targetUserId, action, username, fullName, role, details = null) => {
    try {
        db.prepare('INSERT INTO user_history (performed_by,target_user_id,action,username,full_name,role,details) VALUES (?,?,?,?,?,?,?)')
            .run(performedBy ?? null, targetUserId ?? null, action, username, fullName, role, details ?? null);
    } catch (err) { console.error('logUserHistory error:', err.message); }
};


// GET /api/users - List all users
exports.getUsers = (req, res) => {
    try {
        const users = db.prepare(`
            SELECT u.id, u.username, u.first_name, u.middle_name, u.last_name, u.extension, u.role, u.email, u.phone, u.is_active, u.avatar_url, u.created_at,
                   u.two_factor_enabled, u.two_factor_method,
                   (SELECT MAX(COALESCE(s.last_seen_at, s.created_at)) FROM user_sessions s WHERE s.user_id = u.id) as last_login_at,
                   COALESCE(creator.username, creator_del.username, 'System') as added_by_username,
                   COALESCE(creator.first_name || ' ' || creator.last_name, creator_del.full_name, 'System') as added_by_name
            FROM users u
            LEFT JOIN user_history uh ON u.id = uh.target_user_id AND uh.action = 'created'
            LEFT JOIN users creator ON uh.performed_by = creator.id
            LEFT JOIN deleted_users_history creator_del ON uh.performed_by = creator_del.deleted_user_id
            WHERE COALESCE(u.is_hidden, 0) = 0
            ORDER BY u.role, u.last_name
        `).all();
        res.json(users);
    } catch (error) {
        res.status(500).json({ message: 'Failed to fetch users', error: error.message });
    }
};

// POST /api/users - Create a new user
exports.createUser = async (req, res) => {
    const { username, firstName, middleName, lastName, extension, role, email, phone } = req.body;
    // Password is optional — auto-generated if not provided
    let providedPassword = req.body.password;

    if (!username || !firstName || !lastName || !role) {
        return res.status(400).json({ message: 'Username, first name, last name, and role are required.' });
    }

    const validRoles = ['admin', 'teacher']; // Super admin can only be created by seeding
    if (!validRoles.includes(role)) {
        return res.status(400).json({ message: 'Invalid role. Must be admin or teacher.' });
    }

    // Validate email syntax/disposable blocklist before creating user (skip strict DNS MX so local/test domains aren't blocked)
    if (email && email.trim()) {
        try {
            const mevResult = await getMEV()(email.trim(), { checkMx: false });
            if (!mevResult.valid) {
                return res.status(400).json({
                    message: mevResult.reason || 'Invalid email address format.',
                    reason: mevResult.reason,
                });
            }
        } catch (mevErr) {
            console.warn('[UserController] Email pre-check skipped due to error:', mevErr.message);
        }
    }

    // Generate secure randomized temporary password for all users if not explicitly provided
    let temporaryPassword;
    if (providedPassword && providedPassword.trim()) {
        temporaryPassword = providedPassword.trim();
    } else {
        const uppercase = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
        const lowercase = 'abcdefghjkmnpqrstuvwxyz';
        const digits = '23456789';
        const symbols = '!@#$%&*';
        const allChars = uppercase + lowercase + digits + symbols;
        const pwdParts = [
            uppercase[crypto.randomInt(0, uppercase.length)],
            lowercase[crypto.randomInt(0, lowercase.length)],
            digits[crypto.randomInt(0, digits.length)],
            symbols[crypto.randomInt(0, symbols.length)],
        ];
        for (let i = 4; i < 10; i++) {
            pwdParts.push(allChars[crypto.randomInt(0, allChars.length)]);
        }
        temporaryPassword = pwdParts.sort(() => crypto.randomInt(-1, 2)).join('');
    }

    try {
        const existing = db.prepare('SELECT id FROM users WHERE username = ?').get(username);
        if (existing) {
            return res.status(409).json({ message: `Username "${username}" is already taken.` });
        }

        const hashedPassword = bcrypt.hashSync(temporaryPassword, 10);
        const result = db.prepare(`
            INSERT INTO users (username, password, first_name, middle_name, last_name, extension, role, email, phone)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        `).run(username, hashedPassword, firstName, middleName || null, lastName, extension || null, role, email || null, phone || null);

        // Return the plaintext password ONCE — it will never be retrievable again
        const newUser = db.prepare('SELECT id FROM users WHERE username = ?').get(username);
        const uid = newUser?.id ?? result.lastInsertRowid;
        const fullName = [firstName, lastName].filter(Boolean).join(' ');
        logActivity(req.user?.id, 'CREATE', 'user', uid, `Added user: ${username} as ${role}`);
        logUserHistory(req.user?.id, uid, 'created', username, fullName, role);
        createNotification(null, 'User Registered', `New ${role} user "${username}" (${fullName}) was registered.`, 'user');

        // Asynchronously send welcome email with credentials if email is provided
        if (email && email.trim()) {
            // QEV: validate email before sending (fire-and-forget with validation)
            (async () => {
                try {
                    const qevResult = await getQEV()(email.trim());
                    if (!qevResult.valid) {
                        console.warn(`[UserController] Skipping welcome email to ${email}: QEV says ${qevResult.reason}`);
                        return;
                    }
                    await sendAccountCreatedEmail({
                        to: email.trim(),
                        username,
                        fullName,
                        role,
                        temporaryPassword,
                    });
                } catch (emailErr) {
                    console.error(`[UserController] Failed to send account created email to ${email}:`, emailErr.message);
                }
            })();
        }

        res.status(201).json({
            message: 'User created successfully',
            userId: result.lastInsertRowid,
            temporaryPassword,
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to create user', error: error.message });
    }
};


// PUT /api/users/:id - Update a user
exports.updateUser = async (req, res) => {
    const { id } = req.params;
    const { firstName, middleName, lastName, extension, role, email, phone } = req.body;

    const validRoles = ['admin', 'teacher'];
    if (role && !validRoles.includes(role)) {
        return res.status(400).json({ message: 'Invalid role. Must be admin or teacher.' });
    }

    try {
        const user = db.prepare('SELECT id, username, role, first_name, middle_name, last_name, extension, email, phone, is_hidden FROM users WHERE id = ?').get(id);
        if (!user) return res.status(404).json({ message: 'User not found.' });

        // Validate email syntax/disposable blocklist if changed and not empty
        if (email !== undefined && email !== null && email.trim() !== '' && email.trim().toLowerCase() !== (user.email || '').trim().toLowerCase()) {
            try {
                const mevResult = await getMEV()(email.trim(), { checkMx: false });
                if (!mevResult.valid) {
                    return res.status(400).json({
                        message: mevResult.reason || 'Invalid email address format.',
                        reason: mevResult.reason,
                    });
                }
            } catch (mevErr) {
                console.warn('[UserController] Email pre-check skipped due to error:', mevErr.message);
            }
        }

        // Prevent self-demotion (locked role for self)
        const effectiveRole = user.id === req.user.id ? user.role : (role || user.role);

        db.prepare(`
            UPDATE users
            SET first_name = ?, middle_name = ?, last_name = ?, extension = ?, role = ?, email = ?, phone = ?, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
            WHERE id = ?
        `).run(firstName, middleName || null, lastName, extension || null, effectiveRole, email || null, phone || null, id);

        const updatedUser = db.prepare('SELECT username FROM users WHERE id = ?').get(id);
        const updatedUsername = updatedUser?.username ?? user.username ?? `#${id}`;
        const fullName = [firstName, lastName].filter(Boolean).join(' ');

        const changes = [];
        if (firstName !== undefined && firstName !== user.first_name) changes.push(`First Name: "${user.first_name || ''}" → "${firstName}"`);
        if (middleName !== undefined && middleName !== (user.middle_name || '')) changes.push(`Middle Name: "${user.middle_name || ''}" → "${middleName || ''}"`);
        if (lastName !== undefined && lastName !== user.last_name) changes.push(`Last Name: "${user.last_name || ''}" → "${lastName}"`);
        if (extension !== undefined && extension !== (user.extension || '')) changes.push(`Extension: "${user.extension || ''}" → "${extension || ''}"`);
        if (role !== undefined && effectiveRole !== user.role) {
            changes.push(`Role: "${user.role}" → "${effectiveRole}"`);
            // Security: Invalidate all active sessions and biometric tokens upon role change
            try {
                db.prepare('DELETE FROM user_sessions WHERE user_id = ?').run(id);
                db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ?').run(id);
                const { emitSessionRevoked } = require('../services/socketService');
                emitSessionRevoked({
                    userId: Number(id),
                    reason: 'role_changed',
                    message: 'Your account role was updated by an administrator. Please sign in again.',
                });
            } catch (_) {}
        }
        if (email !== undefined && email !== (user.email || '')) changes.push(`Email: "${user.email || ''}" → "${email || ''}"`);
        if (phone !== undefined && phone !== (user.phone || '')) changes.push(`Phone: "${user.phone || ''}" → "${phone || ''}"`);

        const changesText = changes.length ? `\n• ${changes.join('\n• ')}` : '';
        const historyDetails = changes.length ? changes.join('\n') : 'Updated profile details';
        logActivity(req.user?.id, 'UPDATE', 'user', id, `Updated user: ${updatedUsername}${changesText}`);
        logUserHistory(req.user?.id, id, 'updated',
            updatedUsername,
            fullName, effectiveRole, historyDetails);

        res.json({ message: 'User updated successfully' });
    } catch (error) {
        res.status(500).json({ message: 'Failed to update user', error: error.message });
    }
};


// PUT /api/users/:id/reset-password - Send password reset link to user's email with expiration time
exports.resetPassword = async (req, res) => {
    const { id } = req.params;
    const { adminPassword, expirationMinutes } = req.body;
    const adminId = req.user.id;
    const expMinutes = Math.min(1440, Math.max(5, parseInt(expirationMinutes, 10) || 15));

    try {
        if (!adminPassword) {
            return res.status(400).json({ message: 'Admin password is required to reset a password.' });
        }

        const adminUser = db.prepare('SELECT id, username, password FROM users WHERE id = ?').get(adminId);
        if (!adminUser || !bcrypt.compareSync(adminPassword, adminUser.password)) {
            return res.status(401).json({ message: 'Incorrect Admin Password.' });
        }

        const user = db.prepare('SELECT id, username, first_name, last_name, role, email, is_hidden FROM users WHERE id = ?').get(id);
        if (!user) return res.status(404).json({ message: 'User not found.' });

        if (user.id === req.user.id) {
            return res.status(403).json({ message: 'Cannot reset your own password via this route. Use the Change Password profile setting.' });
        }

        if (!user.email || !user.email.trim()) {
            return res.status(400).json({
                message: `User @${user.username} does not have a registered email address. Please edit the user profile and add an email address first.`
            });
        }

        // QEV: validate recipient email before sending reset link
        const qevCheck = await getQEV()(user.email.trim());
        if (!qevCheck.valid) {
            return res.status(422).json({
                message: `Cannot send password reset email: the registered address "${user.email}" appears to be invalid or undeliverable (${qevCheck.reason}). Please update the user's email address first.`
            });
        }

        // Invalidate any previous pending reset links for this user
        db.prepare(`
            UPDATE password_reset_links
            SET status = 'expired', expired_notified = 1
            WHERE user_id = ? AND status = 'pending'
        `).run(user.id);

        // Generate cryptographically secure reset token
        const token = crypto.randomBytes(32).toString('hex');
        const expiresAt = new Date(Date.now() + expMinutes * 60 * 1000).toISOString();

        // Insert new reset link record
        db.prepare(`
            INSERT INTO password_reset_links (user_id, admin_id, token, email, status, expires_at)
            VALUES (?, ?, ?, ?, 'pending', ?)
        `).run(user.id, adminId, token, user.email.trim(), expiresAt);

        // Construct reset link URL (auto-detects Cloudflare Tunnel vs LAN IP)
        const baseUrl = getBestServerBaseUrl(req);
        const resetLink = `${baseUrl}/api/auth/reset-password-web?token=${token}`;

        const fullName = [user.first_name, user.last_name].filter(Boolean).join(' ');

        // Send Email with reset link
        try {
            await sendPasswordResetLink({
                to: user.email.trim(),
                username: user.username,
                resetLink: resetLink,
                expiresMinutes: expMinutes,
            });

            // Log activity and history
            const resetDetails = `Password reset link sent to ${user.email.trim()} (expires in ${expMinutes}m)`;
            logActivity(adminId, 'UPDATE', 'user', id, `Sent password reset email link to @${user.username} (${user.email}) - expires in ${expMinutes}m`);
            logUserHistory(adminId, id, 'reset_password_link', user.username, fullName, user.role, resetDetails);

            // Push notification to the initiating Admin
            createNotification(
                adminId,
                'Password Reset Link Sent',
                `Password reset link was successfully sent to @${user.username} (${user.email}). The link will expire in ${expMinutes} minutes.`,
                'user',
                'user',
                user.id
            );

            return res.json({
                message: `Password reset link sent to ${user.email} (expires in ${expMinutes} minutes).`
            });
        } catch (emailErr) {
            // Update link status as failed
            db.prepare("UPDATE password_reset_links SET status = 'failed' WHERE token = ?").run(token);

            // Push notification to Admin that delivery failed
            createNotification(
                adminId,
                'Password Reset Email Failed',
                `Failed to send password reset email to @${user.username} (${user.email}): ${emailErr.message}`,
                'user',
                'user',
                user.id
            );

            return res.status(500).json({
                message: `Failed to deliver reset email to ${user.email}. Please verify SMTP settings.`,
                error: emailErr.message
            });
        }
    } catch (error) {
        res.status(500).json({ message: 'Failed to initiate password reset', error: error.message });
    }
};

// DELETE /api/users/:id - Delete a user

exports.deleteUser = (req, res) => {
    const { id } = req.params;
    const { reason, password } = req.body; 
    const adminId = req.user.id;

    try {
        // 1. Validate inputs
        if (!reason || !password) {
            return res.status(400).json({ message: 'Reason and admin password are required for deletion.' });
        }

        // 2. Verify Admin Password
        const adminUser = db.prepare('SELECT password FROM users WHERE id = ?').get(adminId);
        if (!adminUser || !bcrypt.compareSync(password, adminUser.password)) {
            return res.status(401).json({ message: 'Incorrect Admin Password.' });
        }

        // 3. Fetch target user details (including name fields for snapshot)
        const user = db.prepare('SELECT id, username, first_name, middle_name, last_name, role, is_hidden FROM users WHERE id = ?').get(id);
        
        if (!user) return res.status(404).json({ message: 'User not found.' });
        if (user.id === adminId) return res.status(403).json({ message: 'Cannot delete your own account.' });
        
        if (user.role === 'admin') {
            const adminCount = db.prepare("SELECT COUNT(*) as count FROM users WHERE role = 'admin'").get().count;
            if (adminCount <= 1) return res.status(403).json({ message: 'Cannot delete the last admin account.' });
        }

        // 4. ✅ INSERT SNAPSHOT into deleted_users_history BEFORE deleting the user
        const fullName = [user.first_name, user.middle_name, user.last_name].filter(Boolean).join(' ');
        
        db.prepare(`
            INSERT INTO deleted_users_history (deleted_user_id, username, full_name, role, reason, deleted_by)
            VALUES (?, ?, ?, ?, ?, ?)
        `).run(user.id, user.username, fullName, user.role, reason, adminId);

        // 5. Delete the user
        db.prepare('DELETE FROM users WHERE id = ?').run(id);
        
        // 6. Log activities
        const logMsg = `Deleted user "@${user.username}" (${user.role}). Reason: ${reason}`;
        logActivity(adminId, 'DELETE', 'user', id, logMsg);
        logUserHistory(adminId, id, 'deleted', user.username, fullName, user.role);

        res.json({ message: 'User deleted successfully' });
    } catch (error) {
        res.status(500).json({ message: 'Failed to delete user', error: error.message });
    }
};

// PUT /api/users/:id/status - Toggle user active/inactive
exports.toggleUserStatus = (req, res) => {
    const { id } = req.params;
    const adminId = req.user.id;

    if (parseInt(id) === adminId) {
        return res.status(403).json({ message: 'You cannot deactivate your own account.' });
    }

    try {
        const user = db.prepare('SELECT id, username, first_name, last_name, role, email, is_active, is_hidden FROM users WHERE id = ?').get(id);
        if (!user) return res.status(404).json({ message: 'User not found.' });

        const newStatus = user.is_active === 1 ? 0 : 1;
        db.prepare("UPDATE users SET is_active = ?, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?")
            .run(newStatus, id);

        if (newStatus === 0) {
            // Revoke all FCM push tokens immediately upon deactivation
            db.prepare("DELETE FROM fcm_tokens WHERE user_id = ?").run(id);
            // Security: Invalidate all active sessions and biometric tokens upon deactivation
            try {
                db.prepare("DELETE FROM user_sessions WHERE user_id = ?").run(id);
                db.prepare("DELETE FROM user_biometric_tokens WHERE user_id = ?").run(id);
                const { emitSessionRevoked } = require('../services/socketService');
                emitSessionRevoked({
                    userId: Number(id),
                    reason: 'account_deactivated',
                    message: 'Your account has been deactivated by an administrator.',
                });
            } catch (_) {}
        }

        const statusLabel = newStatus === 1 ? 'Activated' : 'Deactivated';
        const fullName = [user.first_name, user.last_name].filter(Boolean).join(' ');
        const statusDetails = newStatus === 1
            ? 'Account reactivated'
            : 'Account deactivated and active sessions revoked';
        logActivity(adminId, 'UPDATE', 'user', id, `${statusLabel} user: ${user.username}`);
        logUserHistory(adminId, id, statusLabel.toLowerCase(), user.username, fullName, user.role, statusDetails);

        // Asynchronously send status change email if user has a registered email
        if (user.email && user.email.trim()) {
            (async () => {
                try {
                    const mevCheck = await validateEmailMEV(user.email.trim());
                    if (!mevCheck.valid) {
                        console.warn(`[UserController] Skipping status email to ${user.email}: ${mevCheck.reason}`);
                        return;
                    }
                    await sendAccountStatusEmail({
                        to: user.email.trim(),
                        username: user.username,
                        fullName,
                        role: user.role,
                        isActive: newStatus === 1,
                    });
                } catch (emailErr) {
                    console.error(`[UserController] Failed to send account status email to ${user.email}:`, emailErr.message);
                }
            })();
        }

        res.json({ message: `User "${user.username}" has been ${statusLabel.toLowerCase()}.`, is_active: newStatus });
    } catch (error) {
        res.status(500).json({ message: 'Failed to update user status', error: error.message });
    }
};

exports.getTeacherSections = (req, res) => {
    const { teacherId } = req.params;
    const isTeacher = req.user?.role?.toLowerCase() === 'teacher';
    if (isTeacher && req.user.id !== parseInt(teacherId)) {
        return res.status(403).json({ message: 'Unauthorized access to teacher sections.' });
    }

    try {
        const sections = db.prepare(`
            SELECT s.*, ay.year_range as academic_year_range
            FROM sections s
            JOIN teacher_sections ts ON s.id = ts.section_id
            LEFT JOIN academic_years ay ON s.academic_year_id = ay.id
            WHERE ts.teacher_id = ?
            ORDER BY ay.year_range DESC, s.grade_level ASC, s.name ASC
        `).all(teacherId);
        res.json(sections);
    } catch (error) {
        res.status(500).json({ message: 'Failed to fetch teacher sections', error: error.message });
    }
};

// POST /api/users/:teacherId/sections
exports.updateTeacherSections = (req, res) => {
    const { teacherId } = req.params;
    const { sectionIds } = req.body; // Array of section IDs

    if (!Array.isArray(sectionIds)) {
        return res.status(400).json({ message: 'sectionIds must be an array' });
    }

    try {
        db.transaction(() => {
            // Delete existing
            db.prepare('DELETE FROM teacher_sections WHERE teacher_id = ?').run(teacherId);
            
            // Insert new ones
            const insert = db.prepare('INSERT INTO teacher_sections (teacher_id, section_id) VALUES (?, ?)');
            for (const sectionId of sectionIds) {
                insert.run(teacherId, sectionId);
            }
        })();
        res.json({ message: 'Teacher sections updated successfully' });
    } catch (error) {
        res.status(500).json({ message: 'Failed to update teacher sections', error: error.message });
    }
};

// GET /api/users/history?page=1&limit=20&date_from=YYYY-MM-DD&date_to=YYYY-MM-DD (admin only)
exports.getUserHistory = (req, res) => {
    try {
        const page     = Math.max(1, parseInt(req.query.page  || '1'));
        const limit    = Math.min(100, Math.max(1, parseInt(req.query.limit || '20')));
        const offset   = (page - 1) * limit;
        const dateFrom = req.query.date_from || '';
        const dateTo   = req.query.date_to   || '';
        const action   = (req.query.action   || '').trim();
        const role     = req.query.role      || '';
        const search   = (req.query.search   || '').trim();

        const conditions = [];
        const params     = [];

        if (dateFrom) { conditions.push("DATE(h.created_at) >= DATE(?)"); params.push(dateFrom); }
        if (dateTo)   { conditions.push("DATE(h.created_at) <= DATE(?)"); params.push(dateTo);   }
        
        if (action) {
            const actLower = action.toLowerCase();
            if (actLower === 'all' || actLower === 'all actions') {
                // no action filter
            } else if (actLower === 'add' || actLower === 'create' || actLower === 'created') {
                conditions.push("LOWER(h.action) IN ('created', 'create', 'add')");
            } else if (actLower === 'update' || actLower === 'updated') {
                conditions.push("LOWER(h.action) IN ('updated', 'update')");
            } else if (actLower === 'delete' || actLower === 'deleted') {
                conditions.push("LOWER(h.action) IN ('deleted', 'delete')");
            } else if (actLower === 'archive' || actLower === 'archived') {
                conditions.push("(LOWER(h.action) IN ('archived', 'archive') OR h.action LIKE '%archive%')");
            } else {
                conditions.push("LOWER(h.action) = ?");
                params.push(actLower);
            }
        }

        if (role) {
            conditions.push("LOWER(h.role) = LOWER(?)");
            params.push(role);
        }

        if (search) {
            conditions.push("(h.username LIKE ? OR h.full_name LIKE ? OR COALESCE(h.details, '') LIKE ? OR COALESCE(u.username, dh.username, 'System') LIKE ? OR COALESCE(u.first_name || ' ' || u.last_name, dh.full_name, 'System') LIKE ?)");
            params.push(`%${search}%`, `%${search}%`, `%${search}%`, `%${search}%`, `%${search}%`);
        }

        const where = conditions.length ? `WHERE ${conditions.join(' AND ')}` : '';

        const total = db.prepare(`
            SELECT COUNT(*) as count 
            FROM user_history h
            LEFT JOIN users u ON h.performed_by = u.id
            LEFT JOIN deleted_users_history dh ON h.performed_by = dh.deleted_user_id
            ${where}
        `).get(params).count;

        const rows = db.prepare(`
            SELECT
                h.id, h.action, h.username, h.full_name, h.role, h.details, h.created_at,
                COALESCE(u.username, dh.username, 'System') AS performed_by_username,
                COALESCE(u.first_name || ' ' || u.last_name, dh.full_name, 'System') AS performed_by_name
            FROM user_history h
            LEFT JOIN users u ON h.performed_by = u.id
            LEFT JOIN deleted_users_history dh ON h.performed_by = dh.deleted_user_id
            ${where}
            ORDER BY h.created_at DESC
            LIMIT ? OFFSET ?
        `).all([...params, limit, offset]);

        res.json({
            history: rows,
            pagination: { total, page, limit, totalPages: Math.ceil(total / limit) }
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to fetch user history', error: error.message });
    }
};

// POST /api/users/remind-teachers (admin only)
exports.remindTeachers = async (req, res) => {
    try {
        // 1. Get all active teachers who have an email address
        const teachers = db.prepare(`
            SELECT id, username, first_name, middle_name, last_name, email
            FROM users
            WHERE role = 'teacher' AND is_active = 1 AND email IS NOT NULL AND TRIM(email) != ''
        `).all();

        if (teachers.length === 0) {
            return res.json({
                message: 'No active teachers with valid email addresses found.',
                count: 0
            });
        }

        let sentCount = 0;
        let skippedCount = 0;
        const results = [];

        for (const teacher of teachers) {
            const teacherName = `${teacher.first_name} ${teacher.last_name}`.trim();

            // 2. Get sections assigned to this teacher
            const sections = db.prepare(`
                SELECT s.id, s.name, s.grade_level
                FROM teacher_sections ts
                JOIN sections s ON ts.section_id = s.id
                WHERE ts.teacher_id = ?
                ORDER BY s.grade_level ASC, s.name ASC
            `).all(teacher.id);

            if (sections.length === 0) {
                skippedCount++;
                continue;
            }

            const sectionsWithAttentionStudents = [];

            for (const section of sections) {
                // Find enrolled students in this section who have missing mandatory requirements
                const students = db.prepare(`
                    SELECT s.id, s.lrn, s.first_name, s.middle_name, s.last_name, s.extension
                    FROM enrollments e
                    JOIN students s ON e.student_id = s.id
                    WHERE e.section_id = ? AND s.status = 'Enrolled'
                    ORDER BY s.last_name ASC, s.first_name ASC
                `).all(section.id);

                const sectionAttentionStudents = [];

                for (const student of students) {
                    const studentFullName = [student.last_name, student.first_name, student.middle_name, student.extension]
                        .filter(Boolean)
                        .join(' ');

                    // Query missing mandatory docs for this student
                    const missingDocs = db.prepare(`
                        SELECT dr.name
                        FROM document_requirements dr
                        WHERE dr.is_mandatory = 1
                          AND dr.is_enabled = 1
                          AND dr.category IN (
                              SELECT DISTINCT CASE WHEN grade_level <= 10 THEN 'JHS' ELSE 'SHS' END
                              FROM enrollments WHERE student_id = ?
                          )
                          AND dr.id NOT IN (
                              SELECT requirement_id FROM documents
                              WHERE student_id = ? AND status = 'Completed' AND requirement_id IS NOT NULL AND deleted_at IS NULL
                          )
                    `).all(student.id, student.id).map(r => r.name);

                    if (missingDocs.length > 0) {
                        sectionAttentionStudents.push({
                            id: student.id,
                            lrn: student.lrn,
                            name: studentFullName,
                            missingDocs
                        });
                    }
                }

                if (sectionAttentionStudents.length > 0) {
                    sectionsWithAttentionStudents.push({
                        sectionId: section.id,
                        sectionName: section.name,
                        gradeLevel: section.grade_level,
                        students: sectionAttentionStudents
                    });
                }
            }

            if (sectionsWithAttentionStudents.length > 0) {
                try {
                    // QEV: validate teacher email before sending reminder
                    const qevResult = await getQEV()(teacher.email);
                    if (!qevResult.valid) {
                        console.warn(`[RemindTeachers] Skipping ${teacher.email}: QEV says ${qevResult.reason}`);
                        results.push({
                            teacherId: teacher.id,
                            teacherName,
                            email: teacher.email,
                            status: 'skipped',
                            error: `Invalid email: ${qevResult.reason}`
                        });
                        skippedCount++;
                        continue;
                    }
                    await sendTeacherAttentionReminder({
                        to: teacher.email,
                        teacherName,
                        sectionsWithStudents: sectionsWithAttentionStudents
                    });
                    sentCount++;
                    results.push({
                        teacherId: teacher.id,
                        teacherName,
                        email: teacher.email,
                        status: 'sent',
                        sectionsCount: sectionsWithAttentionStudents.length
                    });
                } catch (err) {
                    console.error(`[RemindTeachers] Failed to send email to ${teacher.email}:`, err.message);
                    results.push({
                        teacherId: teacher.id,
                        teacherName,
                        email: teacher.email,
                        status: 'failed',
                        error: err.message
                    });
                }
            } else {
                skippedCount++;
            }
        }

        // Activity log
        logActivity(
            req.user?.id,
            'NOTIFY',
            'user',
            null,
            `Sent document attention reminder emails to ${sentCount} teacher(s)`
        );

        createNotification(
            null,
            'Teacher Reminders Sent',
            `Sent document attention reminder emails to ${sentCount} teacher(s).`,
            'user'
        );

        res.json({
            message: `Sent attention reminders to ${sentCount} teacher${sentCount !== 1 ? 's' : ''}.`,
            sentCount,
            skippedCount,
            results
        });
    } catch (error) {
        console.error('remindTeachers error:', error);
        res.status(500).json({ message: 'Failed to send reminders to teachers', error: error.message });
    }
};

exports.getBestServerBaseUrl = getBestServerBaseUrl;

// POST /api/users/validate-email — validate a single email via QEV (admin only)
exports.validateEmail = async (req, res) => {
    const { email } = req.body;
    if (!email || !email.trim()) {
        return res.status(400).json({ valid: false, reason: 'Email is required' });
    }
    try {
        const result = await validateEmailMEV(email.trim());
        res.json(result);
    } catch (error) {
        res.status(500).json({ valid: false, reason: 'Validation service error', error: error.message });
    }
};
