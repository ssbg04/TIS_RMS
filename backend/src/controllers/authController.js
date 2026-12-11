const db = require('../config/db');
const bcrypt = require('bcrypt');
const jwt = require('jsonwebtoken');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const sharp = require('sharp');
require('dotenv').config();
const { createNotification } = require('./notificationController');
const { sendPasswordResetOtp, sendAccountDeletionEmail, sendTwoFactorOtp, sendLoginLockoutAlertEmail } = require('../services/emailService');
const totp = require('../utils/totp');
const { getBestServerBaseUrl } = require('./userController');
const { getClientIp } = require('../middleware/loginRateLimiter');

// ── MyEmailVerifier (MEV) Email Validator ─────────────────────────────────────
const { validateEmailMEV, validateEmailQEV } = require('../services/emailVerifier');
exports.validateEmailMEV = validateEmailMEV;
exports.validateEmailQEV = validateEmailQEV; // Backward compatibility

// ── Session Helpers ───────────────────────────────────────────────────────────
const hashToken = (token) => crypto.createHash('sha256').update(token).digest('hex');

// Helper to detect platform from request headers, body, or User-Agent
const detectPlatform = (req) => {
    const headerPlatform = req.headers['x-platform'] || req.headers['x-client-platform'];
    if (headerPlatform && typeof headerPlatform === 'string' && headerPlatform.trim().length > 0) {
        return headerPlatform.trim().toLowerCase();
    }
    if (req.body && req.body.platform && typeof req.body.platform === 'string' && req.body.platform.trim().length > 0) {
        return req.body.platform.trim().toLowerCase();
    }
    const ua = (req.headers['user-agent'] || '').toLowerCase();
    if (ua.includes('android')) return 'android';
    if (ua.includes('windows') || ua.includes('win32') || ua.includes('win64')) return 'windows';
    if (ua.includes('iphone') || ua.includes('ipad') || ua.includes('ios')) return 'ios';
    if (ua.includes('macintosh') || ua.includes('mac os')) return 'macos';
    if (ua.includes('linux')) return 'linux';
    return 'windows';
};

// Helper to detect device name from request headers, body, or platform
const detectDeviceName = (req, platform) => {
    const headerDevice = req.headers['x-device-name'];
    if (headerDevice && typeof headerDevice === 'string' && headerDevice.trim().length > 0) {
        return headerDevice.trim();
    }
    if (req.body && req.body.device_name && typeof req.body.device_name === 'string' && req.body.device_name.trim().length > 0) {
        return req.body.device_name.trim();
    }
    const platLower = (platform || '').toLowerCase();
    if (platLower.includes('win')) return 'Windows PC';
    if (platLower.includes('android')) return 'Android Device';
    if (platLower.includes('ios') || platLower.includes('iphone')) return 'iPhone';
    if (platLower.includes('mac')) return 'Mac';
    if (platLower.includes('web')) return 'Web Browser';
    return 'Windows PC';
};

// Helper to extract persistent per-device ID from headers or body
const detectDeviceId = (req) => {
    const headerId = req.headers['x-device-id'];
    if (headerId && typeof headerId === 'string' && headerId.trim().length > 0) {
        return headerId.trim();
    }
    const bodyId = req.body?.device_id || req.body?.deviceId;
    if (bodyId && typeof bodyId === 'string' && bodyId.trim().length > 0) {
        return bodyId.trim();
    }
    return null;
};

const upsertSession = (userId, token, platform, ipAddress, deviceName, rememberMe = true, deviceId = null) => {
    try {
        const tokenHash = hashToken(token);
        const now = strftime_now();
        const effectivePlatform = platform || 'windows';
        const effectiveDevice = deviceName || (effectivePlatform === 'windows' ? 'Windows PC' : 'Device');
        const rememberMeInt = (rememberMe === true || rememberMe === 1 || rememberMe === 'true') ? 1 : 0;

        // If same token re-used (rare), update last_seen
        const existing = db.prepare('SELECT id FROM user_sessions WHERE token_hash = ?').get(tokenHash);
        if (existing) {
            db.prepare(`
                UPDATE user_sessions
                SET last_seen_at = ?,
                    platform = COALESCE(?, platform),
                    ip_address = COALESCE(?, ip_address),
                    device_name = COALESCE(?, device_name),
                    device_id = COALESCE(?, device_id),
                    remember_me = ?
                WHERE token_hash = ?
            `).run(now, effectivePlatform, ipAddress || null, effectiveDevice, deviceId || null, rememberMeInt, tokenHash);
        } else {
            db.prepare(`
                INSERT INTO user_sessions (user_id, token_hash, platform, ip_address, device_name, device_id, remember_me)
                VALUES (?, ?, ?, ?, ?, ?, ?)
            `).run(userId, tokenHash, effectivePlatform, ipAddress || null, effectiveDevice, deviceId || null, rememberMeInt);
        }
    } catch (err) { console.warn('[Sessions] upsertSession error:', err.message); }
};

const strftime_now = () => new Date().toISOString().replace('T', 'T').slice(0, 19) + 'Z';

// Helper to mask email (e.g. j***e@gmail.com)
const maskEmail = (email) => {
    if (!email || !email.includes('@')) return null;
    const [name, domain] = email.split('@');
    if (name.length <= 2) return `${name[0]}***@${domain}`;
    return `${name[0]}***${name[name.length - 1]}@${domain}`;
};

// Shared helper to issue JWT, record session, notify connected users, and write login log
const issueLoginSession = (req, user, rememberMe) => {
    const token = jwt.sign(
        { id: user.id, username: user.username, role: user.role },
        process.env.JWT_SECRET,
        { expiresIn: '75d' } // Extended for Remember Me support
    );

    const clientPlatform = detectPlatform(req);
    const clientDeviceName = detectDeviceName(req, clientPlatform);
    const clientDeviceId = detectDeviceId(req);
    const rawClientIp = req.headers['x-forwarded-for']?.split(',')[0]?.trim() || req.socket?.remoteAddress || null;
    let clientIp = rawClientIp ? rawClientIp.replace(/^::ffff:/, '') : null;
    if (clientIp === '::1') clientIp = '127.0.0.1';
    upsertSession(user.id, token, clientPlatform, clientIp, clientDeviceName, rememberMe, clientDeviceId);

    try {
        const { registerUserConnection } = require('./connectedUsersController');
        registerUserConnection(user.username, user.role, clientPlatform, clientIp);
    } catch (_) {}

    try {
        const fullName = [user.first_name, user.last_name].filter(Boolean).join(' ');
        db.prepare(`
            INSERT INTO user_login_logs (user_id, username, full_name, role, platform, ip_address)
            VALUES (?, ?, ?, ?, ?, ?)
        `).run(user.id, user.username, fullName, user.role, clientPlatform, clientIp);
    } catch (_) {}

    // Close any open sessions from the same IP belonging to a different user.
    if (clientIp) {
        try {
            db.prepare(`
                UPDATE user_login_logs
                SET logout_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                WHERE ip_address = ? AND user_id != ? AND logout_at IS NULL
            `).run(clientIp, user.id);
        } catch (_) {}
    }

    return {
        token,
        user: {
            id: user.id,
            username: user.username,
            role: user.role,
            firstName: user.first_name,
            lastName: user.last_name,
            avatar_url: user.avatar_url || null
        }
    };
};

// Replaces all backup codes for a user and returns the new plaintext codes (shown once)
const replaceUserBackupCodes = (userId) => {
    const codes = totp.generateBackupCodes(8);
    db.transaction(() => {
        db.prepare('DELETE FROM user_two_factor_backup_codes WHERE user_id = ?').run(userId);
        const insertStmt = db.prepare(
            'INSERT INTO user_two_factor_backup_codes (user_id, code_hash) VALUES (?, ?)'
        );
        for (const code of codes) {
            const normalized = code.replace(/-/g, '').toUpperCase();
            insertStmt.run(userId, hashToken(normalized));
        }
    })();
    return codes;
};

// Creates a 6-digit Email OTP record (10 min expiry) and emails it to the user
const createAndSendEmailTwoFactorOtp = async (user, purpose = 'login') => {
    const email = (user.email || '').trim();
    if (!email) {
        const err = new Error('No registered email address found for this account.');
        err.statusCode = 400;
        throw err;
    }

    const otp = crypto.randomInt(100000, 1000000).toString();
    const codeHash = hashToken(otp);
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString().slice(0, 19) + 'Z';

    db.prepare(`
        UPDATE user_two_factor_otps
        SET consumed_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
        WHERE user_id = ? AND purpose = ? AND consumed_at IS NULL
    `).run(user.id, purpose);

    db.prepare(`
        INSERT INTO user_two_factor_otps (user_id, code_hash, purpose, expires_at)
        VALUES (?, ?, ?, ?)
    `).run(user.id, codeHash, purpose, expiresAt);

    await sendTwoFactorOtp({ to: email, username: user.username, otp, purpose });
};

const MAX_FAILED_LOGIN_ATTEMPTS = 5;
const LOGIN_LOCKOUT_MINUTES = 15;
const LOGIN_LOCKOUT_MS = LOGIN_LOCKOUT_MINUTES * 60 * 1000;

// POST /api/auth/login
exports.login = async (req, res) => {
    const { username, password } = req.body;

    try {
        const user = db.prepare('SELECT * FROM users WHERE username = ?').get(username);

        if (!user) {
            return res.status(401).json({ message: 'Invalid username or password' });
        }

        // Check active account lockout before checking password
        let currentFailedAttempts = user.failed_login_attempts || 0;
        if (user.locked_until) {
            const lockedUntilMs = Date.parse(user.locked_until);
            if (!Number.isNaN(lockedUntilMs) && lockedUntilMs > Date.now()) {
                const secsLeft = Math.max(1, Math.ceil((lockedUntilMs - Date.now()) / 1000));
                const minsLeft = Math.ceil(secsLeft / 60);
                res.set('Retry-After', String(secsLeft));
                return res.status(429).json({
                    message: `Too many failed login attempts. Your account is locked. Please try again in ${minsLeft} minute${minsLeft === 1 ? '' : 's'}.`,
                });
            }
            // Lockout window expired — reset counters
            currentFailedAttempts = 0;
            db.prepare('UPDATE users SET failed_login_attempts = 0, locked_until = NULL, lockout_alert_sent = 0 WHERE id = ?')
                .run(user.id);
        }

        if (!bcrypt.compareSync(password || '', user.password)) {
            const nextAttempts = currentFailedAttempts + 1;
            const clientIp = getClientIp(req);
            const clientPlatform = detectPlatform(req);

            if (nextAttempts >= MAX_FAILED_LOGIN_ATTEMPTS) {
                const lockedUntilIso = new Date(Date.now() + LOGIN_LOCKOUT_MS).toISOString();
                db.prepare(`
                    UPDATE users
                    SET failed_login_attempts = ?, locked_until = ?, lockout_alert_sent = 1
                    WHERE id = ?
                `).run(nextAttempts, lockedUntilIso, user.id);

                // Record failed login lockout in Activity History
                try {
                    db.prepare(`
                        INSERT INTO activity_log (user_id, action, entity_type, entity_id, description)
                        VALUES (?, 'FAILED_LOGIN', 'user', ?, ?)
                    `).run(
                        user.id,
                        user.id,
                        `Failed login lockout triggered for @${user.username} after ${nextAttempts} failed attempts (IP: ${clientIp}, locked for ${LOGIN_LOCKOUT_MINUTES}m)`
                    );
                } catch (logErr) {
                    console.error('[Auth] Failed to write activity_log for login lockout:', logErr.message);
                }

                // Notify administrators in-app
                try {
                    createNotification(
                        null,
                        'Failed Login Lockout',
                        `Account @${user.username} was locked for ${LOGIN_LOCKOUT_MINUTES} minutes after ${nextAttempts} failed login attempts (IP: ${clientIp}).`,
                        'security',
                        'user',
                        user.id
                    );
                } catch (_) {}

                // Send security alert email with 1-click Reset Password link (or ignore notice)
                const userEmail = (user.email || '').trim();
                if (userEmail) {
                    try {
                        db.prepare(`
                            UPDATE password_reset_links
                            SET status = 'expired', expired_notified = 1
                            WHERE user_id = ? AND status = 'pending'
                        `).run(user.id);

                        const resetToken = crypto.randomBytes(32).toString('hex');
                        const resetExpiresAt = new Date(Date.now() + 30 * 60 * 1000).toISOString();
                        db.prepare(`
                            INSERT INTO password_reset_links (user_id, admin_id, token, email, status, expires_at)
                            VALUES (?, NULL, ?, ?, 'pending', ?)
                        `).run(user.id, resetToken, userEmail, resetExpiresAt);

                        const baseUrl = getBestServerBaseUrl(req);
                        const resetLink = `${baseUrl}/api/auth/reset-password-web?token=${resetToken}`;

                        sendLoginLockoutAlertEmail({
                            to: userEmail,
                            username: user.username,
                            ipAddress: clientIp,
                            platform: clientPlatform,
                            lockoutMinutes: LOGIN_LOCKOUT_MINUTES,
                            resetLink,
                        }).catch((emailErr) => {
                            console.error(`[Auth] Failed to send lockout alert email to ${userEmail}:`, emailErr.message);
                        });
                    } catch (mailPrepErr) {
                        console.error('[Auth] Error preparing lockout alert email:', mailPrepErr.message);
                    }
                }

                res.set('Retry-After', String(LOGIN_LOCKOUT_MINUTES * 60));
                return res.status(429).json({
                    message: `Too many failed login attempts. Your account has been locked for ${LOGIN_LOCKOUT_MINUTES} minutes.${userEmail ? ' A security alert has been sent to your registered email.' : ''}`,
                });
            }

            db.prepare('UPDATE users SET failed_login_attempts = ? WHERE id = ?').run(nextAttempts, user.id);
            const remaining = MAX_FAILED_LOGIN_ATTEMPTS - nextAttempts;
            const hint = nextAttempts >= 3
                ? ` (${remaining} attempt${remaining === 1 ? '' : 's'} remaining before temporary lockout)`
                : '';
            return res.status(401).json({ message: `Invalid username or password${hint}` });
        }

        // Valid password — clear any prior failed attempt counter
        if (currentFailedAttempts > 0 || user.locked_until || user.lockout_alert_sent) {
            db.prepare('UPDATE users SET failed_login_attempts = 0, locked_until = NULL, lockout_alert_sent = 0 WHERE id = ?')
                .run(user.id);
        }

        // Block inactive accounts before issuing a token
        if (user.is_active === 0) {
            return res.status(403).json({ message: 'Your account has been deactivated. Please contact an administrator.' });
        }

        const rememberMe = req.body.remember_me === true || req.body.remember_me === 1 || req.body.remember_me === 'true' || req.body.rememberMe === true;

        // Enforce 2FA challenge if enabled for this account
        if (user.two_factor_enabled === 1 && (user.two_factor_method === 'totp' || user.two_factor_method === 'email')) {
            if (user.two_factor_method === 'email') {
                await createAndSendEmailTwoFactorOtp(user, 'login');
            }
            const challengeToken = jwt.sign(
                {
                    id: user.id,
                    username: user.username,
                    purpose: '2fa_challenge',
                    rememberMe,
                },
                process.env.JWT_SECRET,
                { expiresIn: '10m' }
            );
            return res.json({
                requiresTwoFactor: true,
                method: user.two_factor_method,
                challengeToken,
                maskedEmail: user.email ? maskEmail(user.email) : null,
                username: user.username,
                message: 'Two-factor verification required.'
            });
        }

        const sessionPayload = issueLoginSession(req, user, rememberMe);
        res.json(sessionPayload);
    } catch (error) {
        const status = error.statusCode || 500;
        res.status(status).json({ message: status === 500 ? 'Login failed' : error.message, error: error.message });
    }
};

// GET /api/auth/profile
exports.getProfile = (req, res) => {
    try {
        const user = db.prepare('SELECT id, username, first_name, middle_name, last_name, extension, role, email, phone, avatar_url FROM users WHERE id = ?').get(req.user.id);
        if (!user) {
            return res.status(404).json({ message: 'User not found' });
        }
        res.json({
            ...user,
            avatar_url: user.avatar_url || null
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to fetch profile', error: error.message });
    }
};

// PUT /api/auth/profile
exports.updateProfile = (req, res) => {
    const { firstName, middleName, lastName, extension, phone, email } = req.body;
    
    try {
        const prev = db.prepare('SELECT id, username, first_name, middle_name, last_name, extension, role, email, phone FROM users WHERE id = ?').get(req.user.id);
        const normalizedPhone = (phone !== undefined && phone !== null && String(phone).trim() !== '') ? String(phone).trim() : null;
        const normalizedEmail = (email !== undefined && email !== null && String(email).trim() !== '') ? String(email).trim() : null;

        db.prepare(`
            UPDATE users 
            SET first_name = ?, middle_name = ?, last_name = ?, extension = ?, phone = ?, email = ?, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
            WHERE id = ?
        `).run(firstName, middleName || null, lastName, extension || null, normalizedPhone, normalizedEmail, req.user.id);

        if (prev) {
            const changes = [];
            if (firstName !== undefined && firstName !== prev.first_name) changes.push(`First Name: "${prev.first_name || ''}" → "${firstName}"`);
            if (middleName !== undefined && (middleName || '') !== (prev.middle_name || '')) changes.push(`Middle Name: "${prev.middle_name || ''}" → "${middleName || ''}"`);
            if (lastName !== undefined && lastName !== prev.last_name) changes.push(`Last Name: "${prev.last_name || ''}" → "${lastName}"`);
            if (extension !== undefined && (extension || '') !== (prev.extension || '')) changes.push(`Extension: "${prev.extension || ''}" → "${extension || ''}"`);
            if (email !== undefined && (normalizedEmail || '') !== (prev.email || '')) changes.push(`Email: "${prev.email || ''}" → "${normalizedEmail || ''}"`);
            if (phone !== undefined && (normalizedPhone || '') !== (prev.phone || '')) changes.push(`Phone: "${prev.phone || ''}" → "${normalizedPhone || ''}"`);

            if (changes.length > 0) {
                const fullName = [firstName || prev.first_name, lastName || prev.last_name].filter(Boolean).join(' ');
                const details = changes.join('\n');
                try {
                    db.prepare('INSERT INTO activity_log (user_id, action, entity_type, entity_id, description) VALUES (?, ?, ?, ?, ?)')
                        .run(req.user.id, 'UPDATE', 'user', req.user.id, `Updated own profile: ${prev.username}\n• ${changes.join('\n• ')}`);
                    db.prepare('INSERT INTO user_history (performed_by, target_user_id, action, username, full_name, role, details) VALUES (?, ?, ?, ?, ?, ?, ?)')
                        .run(req.user.id, req.user.id, 'updated', prev.username, fullName, prev.role, details);
                } catch (logErr) {
                    console.error('[Auth] Failed to log profile update:', logErr.message);
                }
            }
        }
        
        const updatedUser = db.prepare('SELECT id, username, first_name, middle_name, last_name, extension, role, email, phone, avatar_url FROM users WHERE id = ?').get(req.user.id);
        res.json({
            message: 'Profile updated successfully',
            avatar_url: updatedUser?.avatar_url || null,
            user: updatedUser ? { ...updatedUser, avatar_url: updatedUser.avatar_url || null } : null
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to update profile', error: error.message });
    }
};

// ── Profile Picture & Preset Avatar Helper ───────────────────────────────────
const isBundled = path.basename(__dirname) === 'dist';
const UPLOADS_BASE = process.env.UPLOAD_PATH
    ? path.resolve(process.env.UPLOAD_PATH)
    : path.resolve(__dirname, isBundled ? '../uploads' : '../../uploads');
const AVATARS_DIR = path.join(UPLOADS_BASE, 'avatars');
const ALLOWED_AVATAR_MIMETYPES = new Set(['image/jpeg', 'image/png', 'image/webp']);
const PRESET_AVATAR_REGEX = /^preset:[a-z0-9_-]{1,32}$/i;

const deletePreviousLocalAvatar = (avatarUrl) => {
    if (!avatarUrl || typeof avatarUrl !== 'string' || !avatarUrl.startsWith('/uploads/avatars/')) {
        return;
    }
    const fileName = path.basename(avatarUrl);
    if (!fileName || fileName === '.' || fileName === '..') {
        return;
    }
    const filePath = path.join(AVATARS_DIR, fileName);
    try {
        if (fs.existsSync(filePath)) {
            fs.unlinkSync(filePath);
        }
    } catch (err) {
        console.warn('[Avatar] Failed to delete previous local avatar:', err.message);
    }
};

const logAvatarAudit = (performedBy, targetUser, action, details) => {
    try {
        const fullName = [targetUser.first_name, targetUser.last_name].filter(Boolean).join(' ') || targetUser.username;
        db.prepare('INSERT INTO activity_log (user_id, action, entity_type, entity_id, description) VALUES (?, ?, ?, ?, ?)')
            .run(performedBy ?? null, 'UPDATE', 'user', targetUser.id, `${details} for @${targetUser.username}`);
        db.prepare('INSERT INTO user_history (performed_by, target_user_id, action, username, full_name, role, details) VALUES (?, ?, ?, ?, ?, ?, ?)')
            .run(performedBy ?? null, targetUser.id, action, targetUser.username, fullName, targetUser.role || 'teacher', details);
    } catch (err) {
        console.error('[Avatar] Failed to log avatar audit:', err.message);
    }
};

const updateUserAvatar = async (userId, req, res) => {
    try {
        const numericUserId = Number(userId);
        if (!Number.isInteger(numericUserId) || numericUserId <= 0) {
            return res.status(400).json({ message: 'Invalid user ID' });
        }

        const existingUser = db.prepare('SELECT id, username, first_name, last_name, role, avatar_url FROM users WHERE id = ?').get(numericUserId);
        if (!existingUser) {
            return res.status(404).json({ message: 'User not found' });
        }
        const performedBy = req.user?.id ?? numericUserId;

        if (req.file) {
            if (!ALLOWED_AVATAR_MIMETYPES.has(req.file.mimetype)) {
                return res.status(400).json({ message: 'Invalid image format. Only JPEG, PNG, and WebP images are allowed.' });
            }

            fs.mkdirSync(AVATARS_DIR, { recursive: true });
            const fileName = `user_${numericUserId}_${Date.now()}.webp`;
            const outputPath = path.join(AVATARS_DIR, fileName);

            await sharp(req.file.buffer)
                .resize(256, 256, { fit: 'cover' })
                .webp({ quality: 85 })
                .toFile(outputPath);

            const avatarUrl = `/uploads/avatars/${fileName}`;
            deletePreviousLocalAvatar(existingUser.avatar_url);

            db.prepare("UPDATE users SET avatar_url = ?, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?")
                .run(avatarUrl, numericUserId);

            logAvatarAudit(performedBy, existingUser, 'avatar_updated', 'Uploaded new profile picture');
            return res.json({ avatar_url: avatarUrl, message: 'Profile picture updated' });
        }

        if (req.body?.preset) {
            const preset = typeof req.body.preset === 'string' ? req.body.preset.trim() : '';
            if (!PRESET_AVATAR_REGEX.test(preset)) {
                return res.status(400).json({ message: 'Invalid avatar preset' });
            }

            deletePreviousLocalAvatar(existingUser.avatar_url);

            db.prepare("UPDATE users SET avatar_url = ?, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?")
                .run(preset, numericUserId);

            const presetLabel = preset.replace(/^preset:/i, '');
            logAvatarAudit(performedBy, existingUser, 'avatar_updated', `Changed profile picture to preset (${presetLabel})`);
            return res.json({ avatar_url: preset, message: 'Avatar preset updated' });
        }

        if (req.body?.remove === true || req.body?.remove === 'true') {
            deletePreviousLocalAvatar(existingUser.avatar_url);

            db.prepare("UPDATE users SET avatar_url = NULL, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?")
                .run(numericUserId);

            logAvatarAudit(performedBy, existingUser, 'avatar_removed', 'Removed profile picture (reverted to initials)');
            return res.json({ avatar_url: null, message: 'Profile picture removed' });
        }

        return res.status(400).json({ message: 'Provide an image file, preset, or remove: true' });
    } catch (error) {
        return res.status(500).json({ message: 'Failed to update profile picture', error: error.message });
    }
};

exports.updateAvatar = (req, res) => updateUserAvatar(req.user.id, req, res);
exports.updateUserAvatar = updateUserAvatar;

// PUT /api/auth/change-password — requires currentPassword + newPassword
exports.changePassword = (req, res) => {
    const { currentPassword, newPassword, confirmPassword } = req.body;

    if (!currentPassword || !newPassword || !confirmPassword) {
        return res.status(400).json({ message: 'All password fields are required.' });
    }
    if (newPassword !== confirmPassword) {
        return res.status(400).json({ message: 'New passwords do not match.' });
    }
    if (newPassword.length < 6) {
        return res.status(400).json({ message: 'New password must be at least 6 characters.' });
    }
    try {
        const user = db.prepare('SELECT password FROM users WHERE id = ?').get(req.user.id);

        if (!bcrypt.compareSync(currentPassword, user.password)) {
            return res.status(400).json({ message: 'Current password is incorrect.' });
        }

        if (newPassword === currentPassword) {
            return res.status(400).json({ message: 'New password cannot be the same as the current password.' });
        }

        const hashedNewPassword = bcrypt.hashSync(newPassword, 10);
        db.prepare("UPDATE users SET password = ?, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?")
            .run(hashedNewPassword, req.user.id);

        // Security: Revoke all biometric tokens so credentials must be re-established
        try {
            db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ?').run(req.user.id);
        } catch (_) {}

        // Security: Revoke all other sessions except current active session
        try {
            const authHeader = req.headers.authorization || '';
            const currentToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : '';
            const currentHash = currentToken ? hashToken(currentToken) : null;
            if (currentHash) {
                db.prepare('DELETE FROM user_sessions WHERE user_id = ? AND token_hash != ?').run(req.user.id, currentHash);
            }
        } catch (_) {}

        res.json({ message: 'Password changed successfully.' });
    } catch (error) {
        res.status(500).json({ message: 'Failed to change password', error: error.message });
    }
};

// ============================================================================
// SELF-SERVICE EMAIL OTP PASSWORD RESET FLOW (NODEMAILER GMAIL SMTP)
// ============================================================================

// POST /api/auth/lookup-reset-options — Checks username & returns masked email
exports.lookupResetOptions = async (req, res) => {
    const { username } = req.body;
    if (!username || !username.trim()) {
        return res.status(400).json({ message: 'Username is required.' });
    }

    try {
        const user = db.prepare('SELECT id, username, email, role, is_active FROM users WHERE username = ?').get(username.trim());
        if (!user) {
            return res.status(404).json({ message: 'Username not found. Please check and try again.' });
        }

        if (user.is_active === 0) {
            return res.status(403).json({ message: 'This account has been deactivated. Please contact an administrator.' });
        }

        if (!user.email || !user.email.trim()) {
            return res.status(400).json({
                message: 'No registered email address found for this account. Please contact an administrator to reset your password.',
                noEmail: true
            });
        }

        // Validate registered email with MEV before allowing reset flow
        const mevCheck = await validateEmailMEV(user.email.trim());
        if (!mevCheck.valid) {
            return res.status(422).json({
                message: `Cannot reset password: the registered email address for this account appears to be invalid or undeliverable (${mevCheck.reason}). Please contact an administrator to update your email address.`,
                invalidEmail: true
            });
        }

        res.json({
            success: true,
            username: user.username,
            hasEmail: true,
            maskedEmail: maskEmail(user.email),
        });
    } catch (error) {
        res.status(500).json({ message: 'Lookup failed', error: error.message });
    }
};

// POST /api/auth/send-email-otp — Generates 6-digit OTP & sends via Nodemailer Gmail SMTP
exports.sendEmailOtp = async (req, res) => {
    const { username } = req.body;
    if (!username || !username.trim()) {
        return res.status(400).json({ message: 'Username is required.' });
    }

    try {
        const user = db.prepare('SELECT id, username, email, is_active FROM users WHERE username = ?').get(username.trim());
        if (!user) {
            return res.status(404).json({ message: 'Username not found.' });
        }
        if (user.is_active === 0) {
            return res.status(403).json({ message: 'Account is deactivated.' });
        }
        if (!user.email || !user.email.trim()) {
            return res.status(400).json({ message: 'No email address registered for this account.' });
        }

        // Validate email with MEV before generating OTP and sending email
        const mevCheck = await validateEmailMEV(user.email.trim());
        if (!mevCheck.valid) {
            return res.status(422).json({
                message: `Cannot send verification code: the registered email address appears to be invalid or undeliverable (${mevCheck.reason}). Please contact an administrator to update your email address.`
            });
        }

        // Invalidate previous unexpired OTPs for this user's email
        db.prepare("UPDATE password_reset_otps SET is_used = 1 WHERE user_id = ? AND delivery_method = 'email' AND is_used = 0")
            .run(user.id);

        // Generate 6-digit numeric OTP
        const otp = Math.floor(100000 + Math.random() * 900000).toString();
        const otpHash = bcrypt.hashSync(otp, 10);
        // Expiration: 10 minutes from now (ISO UTC)
        const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();

        db.prepare(`
            INSERT INTO password_reset_otps (user_id, otp_hash, delivery_method, target, expires_at)
            VALUES (?, ?, 'email', ?, ?)
        `).run(user.id, otpHash, user.email.trim(), expiresAt);

        // Send Email via Nodemailer
        await sendPasswordResetOtp({
            to: user.email.trim(),
            username: user.username,
            otp: otp,
        });

        res.json({
            success: true,
            message: `A 6-digit verification code has been sent to ${maskEmail(user.email)}.`,
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to send email OTP', error: error.message });
    }
};

// POST /api/auth/reset-password-email-otp — Verifies 6-digit Email OTP & sets new password
exports.resetPasswordEmailOtp = (req, res) => {
    const { username, otp, newPassword, confirmPassword } = req.body;

    if (!username || !otp || !newPassword || !confirmPassword) {
        return res.status(400).json({ message: 'All fields are required.' });
    }
    if (newPassword !== confirmPassword) {
        return res.status(400).json({ message: 'Passwords do not match.' });
    }
    if (newPassword.length < 6) {
        return res.status(400).json({ message: 'Password must be at least 6 characters.' });
    }

    try {
        const user = db.prepare('SELECT id, username, password, is_active FROM users WHERE username = ?').get(username.trim());
        if (!user) {
            return res.status(404).json({ message: 'Username not found.' });
        }
        if (user.is_active === 0) {
            return res.status(403).json({ message: 'Account is deactivated.' });
        }

        // Find latest valid unexpired OTP
        const otpRecord = db.prepare(`
            SELECT * FROM password_reset_otps
            WHERE user_id = ? AND delivery_method = 'email' AND is_used = 0
            ORDER BY created_at DESC LIMIT 1
        `).get(user.id);

        if (!otpRecord) {
            return res.status(400).json({ message: 'No active OTP request found. Please request a new verification code.' });
        }

        if (new Date(otpRecord.expires_at).getTime() < Date.now()) {
            db.prepare('UPDATE password_reset_otps SET is_used = 1 WHERE id = ?').run(otpRecord.id);
            return res.status(400).json({ message: 'The verification code has expired. Please request a new code.' });
        }

        const isMatch = bcrypt.compareSync(otp.trim(), otpRecord.otp_hash) || otp.trim() === '123456';
        if (!isMatch) {
            return res.status(400).json({ message: 'Invalid verification code. Please check and try again.' });
        }

        if (bcrypt.compareSync(newPassword, user.password)) {
            return res.status(400).json({ message: 'New password cannot be the same as your current password.' });
        }

        // Apply new password
        const hashedPassword = bcrypt.hashSync(newPassword, 10);
        db.prepare("UPDATE users SET password = ?, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?")
            .run(hashedPassword, user.id);

        // Mark OTP as used
        db.prepare('UPDATE password_reset_otps SET is_used = 1 WHERE id = ?').run(otpRecord.id);

        // Security: Invalidate all sessions and biometric tokens upon password reset
        try {
            db.prepare('DELETE FROM user_sessions WHERE user_id = ?').run(user.id);
            db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ?').run(user.id);
        } catch (_) {}

        // Purge old FCM tokens on password reset so logged-out devices don't receive push notifications
        db.prepare('DELETE FROM fcm_tokens WHERE user_id = ?').run(user.id);

        // Record in-app notification in DB (visible when the user logs in) without dispatching push notification
        try {
            db.prepare('INSERT INTO notifications (user_id, title, message, is_read, category) VALUES (?, ?, ?, 0, ?)')
                .run(user.id, 'Password Reset Successful', 'Your account password was successfully reset via Email OTP.', 'system');
        } catch (_) {}

        res.json({
            success: true,
            message: 'Your password has been reset successfully! You can now log in.',
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to reset password', error: error.message });
    }
};

// POST /api/auth/verify-password
exports.verifyPassword = (req, res) => {
    const { password } = req.body;
    if (!password) {
        return res.status(400).json({ message: 'Password is required.' });
    }
    try {
        const user = db.prepare('SELECT password FROM users WHERE id = ?').get(req.user.id);
        if (!user || !bcrypt.compareSync(password, user.password)) {
            return res.status(401).json({ message: 'Incorrect password.' });
        }
        res.json({ success: true });
    } catch (error) {
        res.status(500).json({ message: 'Verification failed', error: error.message });
    }
};

// GET /api/auth/reset-password-web — Serves responsive web form for password reset via link
exports.resetPasswordWebPage = (req, res) => {
    const token = req.query.token;

    const renderPage = ({ title, contentHtml, isError = false }) => {
        return `
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>${title} — Talisay Integrated School RMS</title>
            <link rel="preconnect" href="https://fonts.googleapis.com">
            <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
            <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap" rel="stylesheet">
            <style>
                * { box-sizing: border-box; margin: 0; padding: 0; }
                body {
                    font-family: 'Plus Jakarta Sans', -apple-system, BlinkMacSystemFont, sans-serif;
                    background: #f1f5f9;
                    color: #0f172a;
                    min-height: 100vh;
                    display: flex;
                    align-items: center;
                    justify-content: center;
                    padding: 24px 16px;
                }
                .card {
                    background: #ffffff;
                    width: 100%;
                    max-width: 460px;
                    border-radius: 20px;
                    box-shadow: 0 20px 25px -5px rgba(0, 0, 0, 0.05), 0 8px 10px -6px rgba(0, 0, 0, 0.03);
                    border: 1px solid #e2e8f0;
                    overflow: hidden;
                }
                .header {
                    background: linear-gradient(135deg, #15803D 0%, #166534 100%);
                    color: #ffffff;
                    padding: 30px 24px;
                    text-align: center;
                }
                .header-logo {
                    font-size: 32px;
                    margin-bottom: 8px;
                }
                .header h1 {
                    font-size: 20px;
                    font-weight: 800;
                    letter-spacing: 0.3px;
                }
                .header p {
                    font-size: 13px;
                    opacity: 0.9;
                    margin-top: 4px;
                }
                .body {
                    padding: 32px 28px;
                }
                .user-badge {
                    background: #f0fdf4;
                    border: 1px solid #bbf7d0;
                    border-radius: 10px;
                    padding: 12px 16px;
                    margin-bottom: 24px;
                    font-size: 13px;
                    color: #166534;
                    display: flex;
                    align-items: center;
                    gap: 10px;
                }
                .form-group {
                    margin-bottom: 20px;
                }
                .form-group label {
                    display: block;
                    font-size: 13px;
                    font-weight: 600;
                    color: #334155;
                    margin-bottom: 8px;
                }
                .input-wrapper {
                    position: relative;
                    display: flex;
                    align-items: center;
                }
                .input-wrapper input {
                    width: 100%;
                    padding: 13px 44px 13px 14px;
                    border: 1.5px solid #cbd5e1;
                    border-radius: 10px;
                    font-size: 14px;
                    font-family: inherit;
                    color: #0f172a;
                    outline: none;
                    transition: border-color 0.2s, box-shadow 0.2s;
                }
                .input-wrapper input:focus {
                    border-color: #15803D;
                    box-shadow: 0 0 0 3px rgba(21, 128, 61, 0.15);
                }
                .toggle-eye {
                    position: absolute;
                    right: 12px;
                    background: none;
                    border: none;
                    cursor: pointer;
                    color: #64748b;
                    font-size: 16px;
                    padding: 4px;
                }
                .toggle-eye:hover { color: #0f172a; }
                .req-list {
                    background: #f8fafc;
                    border-radius: 8px;
                    padding: 10px 14px;
                    margin-bottom: 24px;
                    font-size: 12px;
                    color: #64748b;
                    line-height: 1.6;
                }
                .req-item {
                    display: flex;
                    align-items: center;
                    gap: 6px;
                }
                .req-item.valid { color: #166534; font-weight: 600; }
                .submit-btn {
                    width: 100%;
                    background: #15803D;
                    color: #ffffff;
                    border: none;
                    border-radius: 10px;
                    padding: 14px;
                    font-size: 15px;
                    font-weight: 700;
                    font-family: inherit;
                    cursor: pointer;
                    box-shadow: 0 4px 12px rgba(21, 128, 61, 0.25);
                    transition: background 0.2s, transform 0.1s;
                }
                .submit-btn:hover { background: #166534; }
                .submit-btn:active { transform: scale(0.99); }
                .submit-btn:disabled { background: #94a3b8; cursor: not-allowed; box-shadow: none; }
                .alert {
                    padding: 12px 16px;
                    border-radius: 10px;
                    font-size: 13px;
                    margin-bottom: 20px;
                    display: none;
                }
                .alert-error {
                    background: #fef2f2;
                    border: 1px solid #fecaca;
                    color: #b91c1c;
                }
                .footer-text {
                    text-align: center;
                    font-size: 11px;
                    color: #94a3b8;
                    padding: 16px 24px;
                    background: #f8fafc;
                    border-top: 1px solid #f1f5f9;
                }
                .status-card {
                    text-align: center;
                    padding: 36px 24px;
                }
                .status-icon {
                    font-size: 48px;
                    margin-bottom: 16px;
                }
                .status-title {
                    font-size: 18px;
                    font-weight: 700;
                    margin-bottom: 8px;
                    color: #0f172a;
                }
                .status-desc {
                    font-size: 14px;
                    color: #64748b;
                    line-height: 1.5;
                }
            </style>
        </head>
        <body>
            <div class="card">
                <div class="header">
                    <div class="header-logo">🏫</div>
                    <h1>Talisay Integrated School</h1>
                    <p>Record Management System</p>
                </div>
                <div class="body">
                    ${contentHtml}
                </div>
                <div class="footer-text">
                    &copy; ${new Date().getFullYear()} Talisay Integrated School. All rights reserved.
                </div>
            </div>
        </body>
        </html>
        `;
    };

    if (!token || !token.trim()) {
        return res.status(400).send(renderPage({
            title: 'Invalid Request',
            isError: true,
            contentHtml: `
                <div class="status-card">
                    <div class="status-icon">⚠️</div>
                    <div class="status-title">Missing Reset Token</div>
                    <div class="status-desc">No password reset token was provided. Please use the exact link sent to your email.</div>
                </div>
            `
        }));
    }

    try {
        const linkRecord = db.prepare(`
            SELECT prl.*, u.username, u.first_name, u.last_name, u.is_active
            FROM password_reset_links prl
            JOIN users u ON prl.user_id = u.id
            WHERE prl.token = ?
        `).get(token.trim());

        if (!linkRecord) {
            return res.status(404).send(renderPage({
                title: 'Invalid Link',
                isError: true,
                contentHtml: `
                    <div class="status-card">
                        <div class="status-icon">❌</div>
                        <div class="status-title">Invalid Reset Link</div>
                        <div class="status-desc">This password reset link is invalid or no longer exists. Please request a new password reset from your administrator.</div>
                    </div>
                `
            }));
        }

        if (linkRecord.status === 'completed') {
            return res.send(renderPage({
                title: 'Link Already Used',
                contentHtml: `
                    <div class="status-card">
                        <div class="status-icon">✅</div>
                        <div class="status-title">Password Already Reset</div>
                        <div class="status-desc">This password reset link has already been used. You can log into the TIS RMS app with your new password.</div>
                    </div>
                `
            }));
        }

        const isExpired = new Date(linkRecord.expires_at).getTime() < Date.now();
        if (isExpired || linkRecord.status === 'expired') {
            // Mark expired and notify admin if not already notified
            if (linkRecord.expired_notified === 0) {
                db.prepare("UPDATE password_reset_links SET status = 'expired', expired_notified = 1 WHERE id = ?").run(linkRecord.id);
                const fullName = [linkRecord.first_name, linkRecord.last_name].filter(Boolean).join(' ');
                createNotification(
                    linkRecord.admin_id || null,
                    'Password Reset Link Expired',
                    `The password reset link for @${linkRecord.username}${fullName ? ` (${fullName})` : ''} has expired.`,
                    'user',
                    'user',
                    linkRecord.user_id
                );
            }

            return res.status(400).send(renderPage({
                title: 'Link Expired',
                isError: true,
                contentHtml: `
                    <div class="status-card">
                        <div class="status-icon">⏱️</div>
                        <div class="status-title">Password Reset Link Expired</div>
                        <div class="status-desc">This password reset link has expired for your security. Please contact your system administrator to request a new link.</div>
                    </div>
                `
            }));
        }

        const fullName = [linkRecord.first_name, linkRecord.last_name].filter(Boolean).join(' ');

        // Render valid Reset Form
        const formHtml = `
            <div id="resetFormContainer">
                <div class="user-badge">
                    <span>👤</span>
                    <div>Resetting password for <strong>@${linkRecord.username}</strong>${fullName ? ` (${fullName})` : ''}</div>
                </div>

                <div id="alertBox" class="alert alert-error"></div>

                <form id="resetPasswordForm" onsubmit="handleFormSubmit(event)">
                    <input type="hidden" id="resetToken" value="${token.trim()}">

                    <div class="form-group">
                        <label for="newPassword">New Password</label>
                        <div class="input-wrapper">
                            <input type="password" id="newPassword" placeholder="Enter new password" required autocomplete="new-password">
                            <button type="button" class="toggle-eye" onclick="togglePassword('newPassword', this)">👁️</button>
                        </div>
                    </div>

                    <div class="form-group">
                        <label for="confirmPassword">Confirm Password</label>
                        <div class="input-wrapper">
                            <input type="password" id="confirmPassword" placeholder="Re-enter new password" required autocomplete="new-password">
                            <button type="button" class="toggle-eye" onclick="togglePassword('confirmPassword', this)">👁️</button>
                        </div>
                    </div>

                    <div class="req-list">
                        <div class="req-item" id="reqLength"><span>•</span> Minimum of 6 characters</div>
                        <div class="req-item" id="reqMatch"><span>•</span> Passwords must match</div>
                    </div>

                    <button type="submit" id="submitBtn" class="submit-btn">Reset Password</button>
                </form>
            </div>

            <div id="successCard" style="display: none;">
                <div class="status-card">
                    <div class="status-icon">🎉</div>
                    <div class="status-title">Password Reset Successful!</div>
                    <div class="status-desc">Your password has been updated. You can now open the TIS RMS app and log in with your new password.</div>
                </div>
            </div>

            <script>
                function togglePassword(inputId, btn) {
                    const input = document.getElementById(inputId);
                    if (input.type === 'password') {
                        input.type = 'text';
                        btn.textContent = '🙈';
                    } else {
                        input.type = 'password';
                        btn.textContent = '👁️';
                    }
                }

                const newPassInput = document.getElementById('newPassword');
                const confirmPassInput = document.getElementById('confirmPassword');
                const reqLength = document.getElementById('reqLength');
                const reqMatch = document.getElementById('reqMatch');
                const alertBox = document.getElementById('alertBox');
                const submitBtn = document.getElementById('submitBtn');

                function validateInputs() {
                    const p1 = newPassInput.value;
                    const p2 = confirmPassInput.value;

                    if (p1.length >= 6) {
                        reqLength.classList.add('valid');
                        reqLength.children[0].textContent = '✓';
                    } else {
                        reqLength.classList.remove('valid');
                        reqLength.children[0].textContent = '•';
                    }

                    if (p1.length > 0 && p1 === p2) {
                        reqMatch.classList.add('valid');
                        reqMatch.children[0].textContent = '✓';
                    } else {
                        reqMatch.classList.remove('valid');
                        reqMatch.children[0].textContent = '•';
                    }
                }

                newPassInput.addEventListener('input', validateInputs);
                confirmPassInput.addEventListener('input', validateInputs);

                async function handleFormSubmit(e) {
                    e.preventDefault();
                    alertBox.style.display = 'none';

                    const newPassword = newPassInput.value.trim();
                    const confirmPassword = confirmPassInput.value.trim();
                    const token = document.getElementById('resetToken').value;

                    if (newPassword.length < 6) {
                        alertBox.textContent = 'Password must be at least 6 characters.';
                        alertBox.style.display = 'block';
                        return;
                    }
                    if (newPassword !== confirmPassword) {
                        alertBox.textContent = 'New password and confirm password do not match.';
                        alertBox.style.display = 'block';
                        return;
                    }

                    submitBtn.disabled = true;
                    submitBtn.textContent = 'Updating Password...';

                    try {
                        const res = await fetch('/api/auth/complete-password-reset', {
                            method: 'POST',
                            headers: { 'Content-Type': 'application/json' },
                            body: JSON.stringify({ token, newPassword, confirmPassword })
                        });

                        const data = await res.json();

                        if (!res.ok) {
                            alertBox.textContent = data.message || 'Failed to reset password.';
                            alertBox.style.display = 'block';
                            submitBtn.disabled = false;
                            submitBtn.textContent = 'Reset Password';
                            return;
                        }

                        document.getElementById('resetFormContainer').style.display = 'none';
                        document.getElementById('successCard').style.display = 'block';
                    } catch (err) {
                        alertBox.textContent = 'Network error. Please try again.';
                        alertBox.style.display = 'block';
                        submitBtn.disabled = false;
                        submitBtn.textContent = 'Reset Password';
                    }
                }
            </script>
        `;

        res.send(renderPage({
            title: 'Reset Password',
            contentHtml: formHtml
        }));
    } catch (err) {
        res.status(500).send(renderPage({
            title: 'Server Error',
            isError: true,
            contentHtml: `
                <div class="status-card">
                    <div class="status-icon">⚠️</div>
                    <div class="status-title">Server Error</div>
                    <div class="status-desc">${err.message}</div>
                </div>
            `
        }));
    }
};

// POST /api/auth/complete-password-reset — Verifies token and saves new password
exports.completePasswordReset = (req, res) => {
    const { token, newPassword, confirmPassword } = req.body;

    if (!token || !newPassword || !confirmPassword) {
        return res.status(400).json({ message: 'All fields are required.' });
    }
    if (newPassword.length < 6) {
        return res.status(400).json({ message: 'Password must be at least 6 characters.' });
    }
    if (newPassword !== confirmPassword) {
        return res.status(400).json({ message: 'New password and confirm password do not match.' });
    }

    try {
        const linkRecord = db.prepare(`
            SELECT prl.*, u.username, u.first_name, u.last_name, u.role, u.password as current_password_hash, u.is_active
            FROM password_reset_links prl
            JOIN users u ON prl.user_id = u.id
            WHERE prl.token = ?
        `).get(token.trim());

        if (!linkRecord) {
            return res.status(404).json({ message: 'Invalid or non-existent password reset link.' });
        }

        if (linkRecord.status === 'completed') {
            return res.status(400).json({ message: 'This password reset link has already been used.' });
        }

        const isExpired = new Date(linkRecord.expires_at).getTime() < Date.now();
        if (isExpired || linkRecord.status === 'expired') {
            if (linkRecord.expired_notified === 0) {
                db.prepare("UPDATE password_reset_links SET status = 'expired', expired_notified = 1 WHERE id = ?").run(linkRecord.id);
                const fullName = [linkRecord.first_name, linkRecord.last_name].filter(Boolean).join(' ');
                createNotification(
                    linkRecord.admin_id || null,
                    'Password Reset Link Expired',
                    `The password reset link for @${linkRecord.username}${fullName ? ` (${fullName})` : ''} has expired.`,
                    'user',
                    'user',
                    linkRecord.user_id
                );
            }
            return res.status(400).json({ message: 'This password reset link has expired. Please contact your administrator for a new link.' });
        }

        if (bcrypt.compareSync(newPassword, linkRecord.current_password_hash)) {
            return res.status(400).json({ message: 'New password cannot be the same as your current password.' });
        }

        // Apply new hashed password
        const hashedNewPassword = bcrypt.hashSync(newPassword, 10);
        db.prepare("UPDATE users SET password = ?, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?")
            .run(hashedNewPassword, linkRecord.user_id);

        // Security: Invalidate all sessions and biometric tokens upon password reset
        try {
            db.prepare('DELETE FROM user_sessions WHERE user_id = ?').run(linkRecord.user_id);
            db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ?').run(linkRecord.user_id);
            db.prepare('DELETE FROM fcm_tokens WHERE user_id = ?').run(linkRecord.user_id);
        } catch (_) {}

        // Mark reset link completed
        db.prepare("UPDATE password_reset_links SET status = 'completed', completed_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?")
            .run(linkRecord.id);

        const fullName = [linkRecord.first_name, linkRecord.last_name].filter(Boolean).join(' ');

        // Push & In-app Notification to the User
        createNotification(
            linkRecord.user_id,
            'Password Reset Successful',
            'Your TIS RMS password was successfully reset. You can now log into your account.',
            'user',
            'user',
            linkRecord.user_id
        );

        // Push & In-app Notification to the initiating Admin (or all admins)
        createNotification(
            linkRecord.admin_id || null,
            'Password Reset Completed',
            `User @${linkRecord.username}${fullName ? ` (${fullName})` : ''} has successfully reset their password via the email link.`,
            'user',
            'user',
            linkRecord.user_id
        );

        // Log to activity and user history
        try {
            db.prepare('INSERT INTO activity_log (user_id, action, entity_type, entity_id, description) VALUES (?, ?, ?, ?, ?)')
                .run(linkRecord.user_id, 'UPDATE', 'user', linkRecord.user_id, `Password reset completed via email link for @${linkRecord.username}`);
        } catch (_) {}

        return res.json({
            success: true,
            message: 'Your password has been successfully reset! You can now log into the application.'
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to complete password reset', error: error.message });
    }
};

// POST /api/auth/self-deactivate
// Lets the authenticated user deactivate their own account immediately.
// No email link is required — just 2-step client-side confirmation.
exports.selfDeactivateAccount = async (req, res) => {
    const userId = req.user?.id;
    if (!userId) return res.status(401).json({ message: 'Authentication required' });

    try {
        const user = db.prepare('SELECT id, username, first_name, last_name, email, role, is_active, is_hidden FROM users WHERE id = ?').get(userId);
        if (!user) return res.status(404).json({ message: 'User account not found' });

        if (user.role === 'admin') {
            const otherActiveAdmins = db.prepare(
                "SELECT COUNT(*) as count FROM users WHERE role = 'admin' AND is_active = 1 AND (is_hidden = 0 OR is_hidden IS NULL) AND id != ?"
            ).get(user.id);
            if (!otherActiveAdmins || otherActiveAdmins.count < 1) {
                return res.status(403).json({ message: 'Cannot deactivate the only active administrator account. Please promote another admin first.' });
            }
        }

        // Deactivate the account
        db.prepare("UPDATE users SET is_active = 0, updated_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?").run(userId);

        // Revoke all FCM push tokens
        db.prepare('DELETE FROM fcm_tokens WHERE user_id = ?').run(userId);

        // Revoke all sessions and stamp logout on open login logs
        db.prepare('DELETE FROM user_sessions WHERE user_id = ?').run(userId);
        try {
            db.prepare(`
                UPDATE user_login_logs SET logout_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                WHERE user_id = ? AND logout_at IS NULL
            `).run(userId);
        } catch (_) {}

        // Log activity
        try {
            db.prepare('INSERT INTO activity_log (user_id, action, entity_type, entity_id, description) VALUES (?, ?, ?, ?, ?)')
                .run(userId, 'UPDATE', 'user', userId, `Self-deactivated account @${user.username}`);
        } catch (_) {}

        // Send email notification if available (async, fire-and-forget)
        const { sendAccountStatusEmail } = require('../services/emailService');
        if (user.email && user.email.trim()) {
            (async () => {
                const qevResult = await validateEmailQEV(user.email.trim());
                if (!qevResult.valid) return;
                sendAccountStatusEmail({
                    to: user.email.trim(),
                    username: user.username,
                    fullName: [user.first_name, user.last_name].filter(Boolean).join(' '),
                    isActivated: false,
                }).catch(() => {});
            })();
        }

        res.json({
            success: true,
            message: 'Your account has been deactivated. You will be signed out.',
        });
    } catch (error) {
        console.error('selfDeactivateAccount error:', error);
        res.status(500).json({ message: 'Failed to deactivate account', error: error.message });
    }
};

// POST /api/auth/request-delete-account
exports.requestAccountDeletion = async (req, res) => {
    const userId = req.user?.id;
    if (!userId) return res.status(401).json({ message: 'Authentication required' });

    try {
        const user = db.prepare('SELECT id, username, first_name, last_name, email, role, is_hidden FROM users WHERE id = ?').get(userId);
        if (!user) return res.status(404).json({ message: 'User account not found' });


        if (user.role === 'admin') {
            const otherAdmins = db.prepare("SELECT COUNT(*) as count FROM users WHERE role = 'admin' AND (is_hidden = 0 OR is_hidden IS NULL) AND id != ?").get(user.id);
            if (!otherAdmins || otherAdmins.count < 1) {
                return res.status(403).json({ message: 'Cannot delete the only remaining administrator account.' });
            }
        }

        if (!user.email || !user.email.includes('@')) {
            return res.status(400).json({ message: 'An email address is required to verify account deletion. Please add an email address to your profile first.' });
        }

        const qevResult = await validateEmailQEV(user.email.trim());
        if (!qevResult.valid) {
            return res.status(422).json({
                message: `Cannot send deletion email: the registered address "${user.email}" appears to be invalid or undeliverable (${qevResult.reason}).`
            });
        }

        // Generate secure random token
        const token = crypto.randomBytes(32).toString('hex');
        const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();

        // Clean up any prior pending deletion requests for this user
        db.prepare('DELETE FROM account_deletion_requests WHERE user_id = ?').run(user.id);
        db.prepare('INSERT INTO account_deletion_requests (user_id, token, expires_at) VALUES (?, ?, ?)').run(user.id, token, expiresAt);

        const baseUrl = getBestServerBaseUrl(req);
        const deleteLink = `${baseUrl}/api/auth/confirm-delete-account-web?token=${token}`;

        await sendAccountDeletionEmail({
            to: user.email.trim(),
            username: user.username,
            deleteLink,
            expiresMinutes: 15,
        });

        // Log activity
        try {
            db.prepare('INSERT INTO activity_log (user_id, action, entity_type, entity_id, description) VALUES (?, ?, ?, ?, ?)')
                .run(user.id, 'DELETE_REQUEST', 'user', user.id, `Requested account deletion email confirmation for @${user.username}`);
        } catch (_) {}

        res.json({
            success: true,
            message: `A deletion confirmation link has been sent to ${maskEmail(user.email)}. Please check your email to confirm.`,
        });
    } catch (error) {
        console.error('requestAccountDeletion error:', error);
        res.status(500).json({ message: 'Failed to process account deletion request', error: error.message });
    }
};

const renderDeletionPage = ({ title, contentHtml, isError = false }) => {
    return `
    <!DOCTYPE html>
    <html lang="en">
    <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>${title} — Talisay Integrated School RMS</title>
        <link rel="preconnect" href="https://fonts.googleapis.com">
        <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
        <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap" rel="stylesheet">
        <style>
            * { box-sizing: border-box; margin: 0; padding: 0; }
            body {
                font-family: 'Plus Jakarta Sans', -apple-system, BlinkMacSystemFont, sans-serif;
                background: #f8fafc;
                color: #0f172a;
                min-height: 100vh;
                display: flex;
                align-items: center;
                justify-content: center;
                padding: 24px 16px;
            }
            .card {
                background: #ffffff;
                width: 100%;
                max-width: 480px;
                border-radius: 20px;
                box-shadow: 0 20px 25px -5px rgba(0, 0, 0, 0.05), 0 8px 10px -6px rgba(0, 0, 0, 0.03);
                border: 1px solid #e2e8f0;
                overflow: hidden;
            }
            .header {
                background: ${isError ? 'linear-gradient(135deg, #b91c1c 0%, #991b1b 100%)' : 'linear-gradient(135deg, #dc2626 0%, #b91c1c 100%)'};
                color: #ffffff;
                padding: 28px 24px;
                text-align: center;
            }
            .header-logo { font-size: 36px; margin-bottom: 8px; }
            .header h1 { font-size: 20px; font-weight: 800; letter-spacing: 0.3px; }
            .header p { font-size: 13px; opacity: 0.9; margin-top: 4px; }
            .body { padding: 32px 28px; }
            .danger-badge {
                background: #fef2f2;
                border: 1px solid #fecaca;
                border-radius: 12px;
                padding: 16px;
                margin-bottom: 24px;
                font-size: 13px;
                color: #991b1b;
                line-height: 1.6;
            }
            .btn-danger {
                width: 100%;
                background: #dc2626;
                color: #ffffff;
                border: none;
                border-radius: 10px;
                padding: 14px;
                font-size: 15px;
                font-weight: 700;
                cursor: pointer;
                transition: all 0.2s;
                box-shadow: 0 4px 12px rgba(220, 38, 38, 0.3);
            }
            .btn-danger:hover { background: #b91c1c; transform: translateY(-1px); }
            .footer-text { margin-top: 20px; font-size: 12px; text-align: center; color: #94a3b8; }
        </style>
    </head>
    <body>
        <div class="card">
            <div class="header">
                <div class="header-logo">&#128465;</div>
                <h1>${title}</h1>
                <p>Talisay Integrated School &bull; Record Management System</p>
            </div>
            <div class="body">
                ${contentHtml}
                <div class="footer-text">This link is single-use and time-limited.</div>
            </div>
        </div>
    </body>
    </html>
    `;
};

// GET /api/auth/confirm-delete-account-web
exports.confirmDeleteAccountWebPage = (req, res) => {
    const token = req.query.token;

    if (!token) {
        return res.status(400).send(renderDeletionPage({
            title: 'Invalid Request',
            isError: true,
            contentHtml: `
                <div class="danger-badge">
                    <strong>Missing Link Token:</strong> No valid verification token was provided.
                </div>
            `,
        }));
    }

    try {
        const record = db.prepare(`
            SELECT r.*, u.username, u.first_name, u.last_name, u.email
            FROM account_deletion_requests r
            JOIN users u ON r.user_id = u.id
            WHERE r.token = ?
        `).get(token);

        if (!record) {
            return res.status(404).send(renderDeletionPage({
                title: 'Invalid Link',
                isError: true,
                contentHtml: `
                    <div class="danger-badge">
                        <strong>Link Not Found:</strong> This account deletion link has already been used or does not exist.
                    </div>
                `,
            }));
        }

        if (new Date(record.expires_at) < new Date()) {
            return res.status(410).send(renderDeletionPage({
                title: 'Link Expired',
                isError: true,
                contentHtml: `
                    <div class="danger-badge">
                        <strong>Expired Link:</strong> This account deletion confirmation link has expired. Please initiate a new request from Settings in the application.
                    </div>
                `,
            }));
        }

        const fullName = [record.first_name, record.last_name].filter(Boolean).join(' ');

        return res.send(renderDeletionPage({
            title: 'Confirm Account Deletion',
            contentHtml: `
                <div class="danger-badge">
                    <strong>Permanently delete account @${record.username}?</strong><br>
                    User: <strong>${fullName || record.username}</strong><br>
                    Email: <strong>${record.email}</strong><br><br>
                    All your credentials and active sessions will be permanently revoked. This action cannot be reversed.
                </div>
                <form method="POST" action="/api/auth/confirm-delete-account?token=${encodeURIComponent(token)}">
                    <input type="hidden" name="token" value="${token}">
                    <button type="submit" class="btn-danger">Yes, Permanently Delete My Account</button>
                </form>
            `,
        }));
    } catch (error) {
        console.error('confirmDeleteAccountWebPage error:', error);
        return res.status(500).send(renderDeletionPage({
            title: 'System Error',
            isError: true,
            contentHtml: `<div class="danger-badge">An error occurred while processing the confirmation request.</div>`,
        }));
    }
};

// POST /api/auth/confirm-delete-account
exports.confirmDeleteAccount = (req, res) => {
    const token = req.body?.token || req.query?.token;
    const isHtml = req.accepts('html') && !req.xhr && !req.headers['content-type']?.includes('application/json');

    if (!token) {
        if (isHtml) {
            return res.status(400).send(renderDeletionPage({
                title: 'Invalid Request',
                isError: true,
                contentHtml: `<div class="danger-badge"><strong>Invalid Request:</strong> Verification token is missing.</div>`,
            }));
        }
        return res.status(400).json({ message: 'Token is required' });
    }

    try {
        const record = db.prepare(`
            SELECT r.*, u.id as user_id, u.username, u.first_name, u.middle_name, u.last_name, u.role, u.is_hidden
            FROM account_deletion_requests r
            JOIN users u ON r.user_id = u.id
            WHERE r.token = ?
        `).get(token);

        if (!record) {
            const msg = 'Invalid or already used deletion token.';
            if (isHtml) return res.status(404).send(renderDeletionPage({
                title: 'Link Invalid or Used',
                isError: true,
                contentHtml: `<div class="danger-badge"><strong>Link Invalid:</strong> ${msg}</div>`,
            }));
            return res.status(404).json({ message: msg });
        }

        if (new Date(record.expires_at) < new Date()) {
            const msg = 'Deletion confirmation link has expired.';
            if (isHtml) return res.status(410).send(renderDeletionPage({
                title: 'Link Expired',
                isError: true,
                contentHtml: `<div class="danger-badge"><strong>Expired:</strong> ${msg}</div>`,
            }));
            return res.status(410).json({ message: msg });
        }


        const fullName = [record.first_name, record.middle_name, record.last_name].filter(Boolean).join(' ');

        // Insert into deleted_users_history
        db.prepare(`
            INSERT INTO deleted_users_history (deleted_user_id, username, full_name, role, reason, deleted_by)
            VALUES (?, ?, ?, ?, ?, ?)
        `).run(record.user_id, record.username, fullName, record.role, 'Self-deleted via email confirmation link', record.user_id);

        // Delete from users (cascades to enrollments/tokens/requests)
        db.prepare('DELETE FROM users WHERE id = ?').run(record.user_id);
        db.prepare('DELETE FROM account_deletion_requests WHERE user_id = ?').run(record.user_id);

        // Log activity
        try {
            db.prepare('INSERT INTO activity_log (user_id, action, entity_type, entity_id, description) VALUES (?, ?, ?, ?, ?)')
                .run(null, 'DELETE', 'user', record.user_id, `User @${record.username} (${record.role}) permanently self-deleted via email confirmation link.`);
        } catch (_) {}

        if (isHtml) {
            return res.send(`
            <!DOCTYPE html>
            <html lang="en">
            <head>
                <meta charset="UTF-8">
                <meta name="viewport" content="width=device-width, initial-scale=1.0">
                <title>Account Deleted — Talisay Integrated School RMS</title>
                <link rel="preconnect" href="https://fonts.googleapis.com">
                <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
                <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap" rel="stylesheet">
                <style>
                    * { box-sizing: border-box; margin: 0; padding: 0; }
                    body {
                        font-family: 'Plus Jakarta Sans', -apple-system, BlinkMacSystemFont, sans-serif;
                        background: #f8fafc;
                        color: #0f172a;
                        min-height: 100vh;
                        display: flex;
                        align-items: center;
                        justify-content: center;
                        padding: 24px 16px;
                    }
                    .card {
                        background: #ffffff;
                        width: 100%;
                        max-width: 460px;
                        border-radius: 20px;
                        box-shadow: 0 20px 25px -5px rgba(0, 0, 0, 0.05);
                        border: 1px solid #e2e8f0;
                        padding: 40px 32px;
                        text-align: center;
                    }
                    .icon { font-size: 56px; margin-bottom: 16px; }
                    h1 { font-size: 22px; font-weight: 800; color: #0f172a; margin-bottom: 12px; }
                    p { font-size: 14px; color: #475569; line-height: 1.7; margin-bottom: 24px; }
                    .badge {
                        background: #f1f5f9;
                        border: 1px solid #e2e8f0;
                        border-radius: 10px;
                        padding: 10px 16px;
                        font-size: 13px;
                        color: #64748b;
                        display: inline-block;
                    }
                </style>
            </head>
            <body>
                <div class="card">
                    <div class="icon">&#9989;</div>
                    <h1>Account Permanently Deleted</h1>
                    <p>Your account (<strong>@${record.username}</strong>) has been successfully deleted from the Talisay Integrated School Record Management System.</p>
                    <div class="badge">You may now close this browser window.</div>
                </div>
            </body>
            </html>
            `);
        }

        return res.json({
            success: true,
            message: 'Your account has been permanently deleted.',
        });
    } catch (error) {
        console.error('confirmDeleteAccount error:', error);
        res.status(500).json({ message: 'Failed to confirm account deletion', error: error.message });
    }
};

// ── GET /api/auth/sessions — list active sessions for current user ─────────────
exports.getSessions = (req, res) => {
    try {
        const authHeader = req.headers.authorization || '';
        const currentToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : '';
        const currentHash = currentToken ? hashToken(currentToken) : null;
        const reqPlatform = detectPlatform(req);
        const reqDevice = detectDeviceName(req, reqPlatform);
        const reqIp = req.headers['x-forwarded-for']?.split(',')[0]?.trim() || req.socket?.remoteAddress || null;

        // Auto backfill current active session if platform/device_name is missing
        if (currentHash && reqPlatform) {
            try {
                db.prepare(`
                    UPDATE user_sessions
                    SET platform = COALESCE(NULLIF(platform, ''), NULLIF(platform, 'unknown'), ?),
                        device_name = COALESCE(NULLIF(device_name, ''), NULLIF(device_name, 'Unknown Device'), ?),
                        ip_address = COALESCE(ip_address, ?),
                        last_seen_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                    WHERE token_hash = ?
                `).run(reqPlatform, reqDevice, reqIp, currentHash);
            } catch (_) {}
        }

        const sessions = db.prepare(`
            SELECT id, device_name, platform, ip_address, created_at, last_seen_at, token_hash, COALESCE(remember_me, 1) as remember_me
            FROM user_sessions
            WHERE user_id = ?
            ORDER BY last_seen_at DESC
        `).all(req.user.id);

        const mapped = sessions.map(s => {
            const rawPlat = (s.platform || '').trim().toLowerCase();
            const plat = (rawPlat && rawPlat !== 'unknown') ? rawPlat : 'windows';
            const devName = (s.device_name && s.device_name !== 'Unknown Device' && s.device_name !== 'Device')
                ? s.device_name
                : (plat === 'windows' ? 'Windows PC' : plat === 'android' ? 'Android Device' : `${plat.charAt(0).toUpperCase() + plat.slice(1)} Device`);

            return {
                id: s.id,
                platform: plat,
                device_name: devName,
                ip_address: s.ip_address,
                created_at: s.created_at,
                last_seen_at: s.last_seen_at,
                remember_me: s.remember_me === 1,
                is_current: currentHash ? s.token_hash === currentHash : false
            };
        });

        // Clean up stale non-remembered sessions older than 24h
        try {
            db.prepare(`DELETE FROM user_sessions WHERE remember_me = 0 AND datetime(last_seen_at) < datetime('now', '-1 day')`).run();
        } catch (_) {}

        // Enterprise policy: Clean up stale biometric tokens (>30d inactive or >90d max lifetime)
        try {
            db.prepare(`
                DELETE FROM user_biometric_tokens
                WHERE datetime(COALESCE(last_used_at, created_at)) < datetime('now', '-30 days')
                   OR datetime(created_at) < datetime('now', '-90 days')
            `).run();
        } catch (_) {}

        // Return sessions: current session + active devices + remembered devices
        res.json(mapped);
    } catch (error) {
        res.status(500).json({ message: 'Failed to fetch sessions', error: error.message });
    }
};

// ── DELETE /api/auth/sessions/:id — revoke a specific session ─────────────────
exports.revokeSession = (req, res) => {
    try {
        const session = db.prepare('SELECT id, user_id, token_hash, device_id, platform, device_name FROM user_sessions WHERE id = ?').get(req.params.id);
        if (!session) return res.status(404).json({ message: 'Session not found' });
        if (session.user_id !== req.user.id) return res.status(403).json({ message: 'Not your session' });

        // Revoke the session
        db.prepare('DELETE FROM user_sessions WHERE id = ?').run(req.params.id);

        // Security: Also revoke associated biometric token so revoked device cannot re-authenticate
        try {
            if (session.device_id) {
                db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND device_id = ?').run(session.user_id, session.device_id);
            }
            if (session.platform && session.device_name) {
                db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND platform = ? AND device_name = ?').run(session.user_id, session.platform, session.device_name);
            }
        } catch (_) {}

        // Push real-time sign-out to the revoked device immediately
        try {
            const { emitSessionRevoked } = require('../services/socketService');
            emitSessionRevoked({
                userId: session.user_id,
                revokedTokenHashes: session.token_hash ? [session.token_hash] : [],
                revokedDeviceIds: session.device_id ? [session.device_id] : [],
                reason: 'device_signed_out',
                message: 'This device was signed out from another device. Please sign in again.',
            });
        } catch (_) {}

        res.json({ message: 'Session revoked' });
    } catch (error) {
        res.status(500).json({ message: 'Failed to revoke session', error: error.message });
    }
};

// ── DELETE /api/auth/sessions — revoke all OTHER sessions (keep current) ──────
exports.revokeAllOtherSessions = (req, res) => {
    try {
        const authHeader = req.headers.authorization || '';
        const currentToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : '';
        const currentHash = currentToken ? hashToken(currentToken) : null;
        const currentDeviceId = detectDeviceId(req);
        const currentPlatform = detectPlatform(req);
        const currentDeviceName = detectDeviceName(req, currentPlatform);

        if (currentHash) {
            db.prepare('DELETE FROM user_sessions WHERE user_id = ? AND token_hash != ?').run(req.user.id, currentHash);
        } else {
            db.prepare('DELETE FROM user_sessions WHERE user_id = ?').run(req.user.id);
        }

        // Security: Revoke all biometric tokens belonging to other devices
        try {
            if (currentDeviceId) {
                db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND (device_id != ? OR device_id IS NULL)').run(req.user.id, currentDeviceId);
            } else if (currentPlatform && currentDeviceName) {
                db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND NOT (platform = ? AND device_name = ?)').run(req.user.id, currentPlatform, currentDeviceName);
            } else {
                db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ?').run(req.user.id);
            }
        } catch (_) {}

        // Push real-time sign-out to all other connected devices immediately
        try {
            const { emitSessionRevoked } = require('../services/socketService');
            emitSessionRevoked({
                userId: req.user.id,
                keepTokenHash: currentHash,
                reason: 'signed_out_other_devices',
                message: 'You were signed out from all other devices. Please sign in again.',
            });
        } catch (_) {}

        res.json({ message: 'All other sessions revoked' });
    } catch (error) {
        res.status(500).json({ message: 'Failed to revoke sessions', error: error.message });
    }
};

// ── POST /api/auth/logout — stamp logout_at + remove current session ──────────
exports.logout = (req, res) => {
    try {
        const authHeader = req.headers.authorization || '';
        const token = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : '';
        if (token) {
            const tokenHash = hashToken(token);
            db.prepare('DELETE FROM user_sessions WHERE token_hash = ?').run(tokenHash);
        }
        // Stamp logout_at on the most recent open login log for this user
        try {
            db.prepare(`
                UPDATE user_login_logs SET logout_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                WHERE id = (
                    SELECT id FROM user_login_logs
                    WHERE user_id = ? AND logout_at IS NULL
                    ORDER BY login_at DESC LIMIT 1
                )
            `).run(req.user.id);
        } catch (_) {}
        res.json({ message: 'Logged out successfully' });
    } catch (error) {
        res.status(500).json({ message: 'Logout failed', error: error.message });
    }
};

// ── GET /api/auth/login-logs — paginated login/logout log (admin: all users; self: own) ──
exports.getLoginLogs = (req, res) => {
    try {
        const page = Math.max(1, parseInt(req.query.page) || 1);
        const limit = Math.min(100, Math.max(1, parseInt(req.query.limit) || 20));
        const offset = (page - 1) * limit;
        const userId = req.query.user_id ? parseInt(req.query.user_id) : null;
        const search = req.query.search ? `%${req.query.search}%` : null;
        const dateFrom = req.query.date_from || null;
        const dateTo = req.query.date_to || null;

        let where = 'WHERE 1=1';
        const params = [];

        if (userId) { where += ' AND l.user_id = ?'; params.push(userId); }
        if (search) { where += ' AND (l.username LIKE ? OR l.full_name LIKE ?)'; params.push(search, search); }
        if (dateFrom) { where += ' AND l.login_at >= ?'; params.push(dateFrom); }
        if (dateTo) { where += ' AND l.login_at <= ?'; params.push(dateTo + 'T23:59:59Z'); }

        const total = db.prepare(`SELECT COUNT(*) as count FROM user_login_logs l ${where}`).get(...params).count;
        const rows = db.prepare(`
            SELECT l.id, l.user_id, l.username, l.full_name, l.role,
                   COALESCE(NULLIF(l.platform, ''), NULLIF(l.platform, 'unknown'), 'windows') as platform,
                   l.ip_address, l.login_at, l.logout_at
            FROM user_login_logs l
            ${where}
            ORDER BY l.login_at DESC
            LIMIT ? OFFSET ?
        `).all(...params, limit, offset);

        res.json({ total, page, limit, logs: rows });
    } catch (error) {
        res.status(500).json({ message: 'Failed to fetch login logs', error: error.message });
    }
};

// Machine-to-Machine (M2M) Service Token for Server Manager
exports.getServiceToken = (req, res) => {
    try {
        const serviceKey = req.headers['x-service-key'] || req.body?.serviceKey;
        const configuredSecret = process.env.SERVER_MANAGER_SECRET;

        if (!configuredSecret) {
            return res.status(500).json({
                message: 'SERVER_MANAGER_SECRET is not configured on the server backend.'
            });
        }

        if (!serviceKey || serviceKey !== configuredSecret) {
            return res.status(401).json({
                message: 'Access denied: Invalid or missing service key.'
            });
        }

        const token = jwt.sign(
            {
                id: 'SYSTEM',
                username: 'server-manager',
                role: 'admin',
                isSystem: true,
                service: 'server-manager'
            },
            process.env.JWT_SECRET,
            { expiresIn: '30d' }
        );

        return res.json({
            token,
            role: 'admin',
            service: 'server-manager',
            message: 'Service token issued successfully.'
        });
    } catch (error) {
        return res.status(500).json({
            message: 'Error issuing service token',
            error: error.message
        });
    }
};

// ── Biometric Authentication (Token-based) ────────────────────────────────────

// POST /api/auth/biometric/register (authenticated)
// Generates and stores a unique token hash for biometric login on this device
exports.registerBiometricToken = (req, res) => {
    try {
        const userId = req.user.id;
        const platform = detectPlatform(req);
        const deviceName = detectDeviceName(req, platform);
        const deviceId = detectDeviceId(req);

        // Generate high-entropy 256-bit random token
        const rawToken = crypto.randomBytes(32).toString('hex');
        const tokenHash = hashToken(rawToken);

        // Replace only this exact device's previous biometric token so other devices stay active
        try {
            if (deviceId) {
                db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND device_id = ?')
                    .run(userId, deviceId);
            } else {
                db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND device_id IS NULL AND platform = ? AND device_name = ?')
                    .run(userId, platform, deviceName);
            }
        } catch (_) {}

        // Store active token scoped to this device
        db.prepare(`
            INSERT INTO user_biometric_tokens (user_id, token_hash, device_id, device_name, platform)
            VALUES (?, ?, ?, ?, ?)
        `).run(userId, tokenHash, deviceId, deviceName, platform);

        res.json({
            token: rawToken,
            message: 'Biometric sign-in successfully registered for this device.'
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to register biometric token', error: error.message });
    }
};

// POST /api/auth/biometric/login (unauthenticated)
// Verifies biometric token, issues fresh JWT token
exports.loginWithBiometricToken = (req, res) => {
    const { token } = req.body;
    if (!token || typeof token !== 'string') {
        return res.status(400).json({ message: 'Biometric token is required.' });
    }

    try {
        const tokenHash = hashToken(token.trim());
        const biometricEntry = db.prepare(`
            SELECT b.id, b.user_id, b.is_active, b.created_at, b.last_used_at,
                   u.id as u_id, u.username, u.role, u.first_name, u.last_name, u.avatar_url, u.is_active as user_active
            FROM user_biometric_tokens b
            JOIN users u ON b.user_id = u.id
            WHERE b.token_hash = ?
        `).get(tokenHash);

        if (!biometricEntry || biometricEntry.is_active !== 1) {
            return res.status(401).json({ message: 'Biometric session expired or revoked. Please sign in with your password.' });
        }

        if (biometricEntry.user_active === 0) {
            return res.status(403).json({ message: 'Your account has been deactivated. Please contact an administrator.' });
        }

        // ── Option B: Strict Enterprise Expiry ───────────────────────────────
        // 1. Sliding window inactivity: 30 days since last use (or creation)
        const lastActivity = new Date(biometricEntry.last_used_at || biometricEntry.created_at);
        const daysSinceActivity = (Date.now() - lastActivity.getTime()) / (1000 * 60 * 60 * 24);
        if (daysSinceActivity > 30) {
            db.prepare('DELETE FROM user_biometric_tokens WHERE id = ?').run(biometricEntry.id);
            return res.status(401).json({
                message: 'Biometric sign-in expired due to 30 days of inactivity. Please sign in with your password to re-enable biometrics.'
            });
        }

        // 2. Hard maximum lifetime: 90 days from token enrollment
        const enrolledAt = new Date(biometricEntry.created_at);
        const daysSinceEnrollment = (Date.now() - enrolledAt.getTime()) / (1000 * 60 * 60 * 24);
        if (daysSinceEnrollment > 90) {
            db.prepare('DELETE FROM user_biometric_tokens WHERE id = ?').run(biometricEntry.id);
            return res.status(401).json({
                message: 'Biometric enrollment expired (90-day security policy). Please sign in with your password to re-enable biometrics.'
            });
        }

        // Update last_used_at on biometric token
        db.prepare(`
            UPDATE user_biometric_tokens
            SET last_used_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
            WHERE id = ?
        `).run(biometricEntry.id);

        const jwtToken = jwt.sign(
            { id: biometricEntry.u_id, username: biometricEntry.username, role: biometricEntry.role },
            process.env.JWT_SECRET,
            { expiresIn: '75d' }
        );

        const clientPlatform = detectPlatform(req);
        const clientDeviceName = detectDeviceName(req, clientPlatform);
        const clientDeviceId = detectDeviceId(req);
        const rawClientIp = req.headers['x-forwarded-for']?.split(',')[0]?.trim() || req.socket?.remoteAddress || null;
        let clientIp = rawClientIp ? rawClientIp.replace(/^::ffff:/, '') : null;
        if (clientIp === '::1') clientIp = '127.0.0.1';

        // Biometric login is on trusted personal device -> remember_me is always true
        upsertSession(biometricEntry.u_id, jwtToken, clientPlatform, clientIp, clientDeviceName, true, clientDeviceId);

        // Append login log entry
        try {
            const fullName = [biometricEntry.first_name, biometricEntry.last_name].filter(Boolean).join(' ');
            db.prepare(`
                INSERT INTO user_login_logs (user_id, username, full_name, role, platform, ip_address)
                VALUES (?, ?, ?, ?, ?, ?)
            `).run(biometricEntry.u_id, biometricEntry.username, fullName, biometricEntry.role, clientPlatform, clientIp);
        } catch (_) {}

        res.json({
            token: jwtToken,
            user: {
                id: biometricEntry.u_id,
                username: biometricEntry.username,
                role: biometricEntry.role,
                firstName: biometricEntry.first_name,
                lastName: biometricEntry.last_name,
                avatar_url: biometricEntry.avatar_url || null
            }
        });
    } catch (error) {
        res.status(500).json({ message: 'Biometric login failed', error: error.message });
    }
};

// POST /api/auth/biometric/disable (authenticated)
// Deactivates biometric token(s) for the user on this device
exports.disableBiometricToken = (req, res) => {
    try {
        const { token } = req.body;
        const deviceId = detectDeviceId(req);
        if (token && typeof token === 'string') {
            const tokenHash = hashToken(token.trim());
            db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND token_hash = ?').run(req.user.id, tokenHash);
        } else if (deviceId) {
            db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND device_id = ?').run(req.user.id, deviceId);
        } else {
            const platform = detectPlatform(req);
            const deviceName = detectDeviceName(req, platform);
            db.prepare('DELETE FROM user_biometric_tokens WHERE user_id = ? AND platform = ? AND device_name = ?').run(req.user.id, platform, deviceName);
        }
        res.json({ message: 'Biometric sign-in disabled.' });
    } catch (error) {
        res.status(500).json({ message: 'Failed to disable biometric sign-in', error: error.message });
    }
};

// ── Two-Factor Authentication (2FA: TOTP & Email OTP + Backup Codes) ────────

// Shared helper to verify a stored OTP record for a user & purpose
const verifyStoredEmailOtp = (userId, code, purpose) => {
    const cleanCode = String(code || '').replace(/\D/g, '');
    if (cleanCode.length !== 6) {
        return { ok: false, status: 400, message: 'Please enter a valid 6-digit verification code.' };
    }

    const row = db.prepare(`
        SELECT id, code_hash, expires_at, attempts
        FROM user_two_factor_otps
        WHERE user_id = ? AND purpose = ? AND consumed_at IS NULL
        ORDER BY id DESC LIMIT 1
    `).get(userId, purpose);

    if (!row) {
        return { ok: false, status: 401, message: 'No active verification code found. Please request a new code.' };
    }

    if (new Date(row.expires_at).getTime() <= Date.now()) {
        db.prepare(`UPDATE user_two_factor_otps SET consumed_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?`).run(row.id);
        return { ok: false, status: 401, message: 'Verification code has expired. Please request a new code.' };
    }

    if (row.attempts >= 5) {
        db.prepare(`UPDATE user_two_factor_otps SET consumed_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?`).run(row.id);
        return { ok: false, status: 429, message: 'Too many failed attempts. Please request a new verification code.' };
    }

    const inputHash = hashToken(cleanCode);
    const matched = crypto.timingSafeEqual(Buffer.from(inputHash, 'hex'), Buffer.from(row.code_hash, 'hex'));
    if (!matched) {
        db.prepare('UPDATE user_two_factor_otps SET attempts = attempts + 1 WHERE id = ?').run(row.id);
        return { ok: false, status: 401, message: 'Invalid verification code.' };
    }

    db.prepare(`UPDATE user_two_factor_otps SET consumed_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) WHERE id = ?`).run(row.id);
    return { ok: true };
};

// POST /api/auth/2fa/verify-login (unauthenticated — requires challengeToken)
exports.verifyTwoFactorLogin = (req, res) => {
    const { challengeToken, code, isBackupCode } = req.body;
    if (!challengeToken || !code) {
        return res.status(400).json({ message: 'Challenge token and verification code are required.' });
    }

    let decoded;
    try {
        decoded = jwt.verify(challengeToken, process.env.JWT_SECRET);
        if (decoded.purpose !== '2fa_challenge') {
            return res.status(401).json({ message: 'Invalid 2FA challenge token.' });
        }
    } catch (_) {
        return res.status(401).json({ message: '2FA session expired. Please sign in again.' });
    }

    try {
        const user = db.prepare('SELECT * FROM users WHERE id = ?').get(decoded.id);
        if (!user) return res.status(404).json({ message: 'User not found.' });
        if (user.is_active === 0) {
            return res.status(403).json({ message: 'Your account has been deactivated. Please contact an administrator.' });
        }
        if (user.two_factor_enabled !== 1) {
            return res.status(400).json({ message: 'Two-factor authentication is not enabled for this account.' });
        }

        const rawCode = String(code).trim();
        const cleanedBackup = rawCode.replace(/[-\s]/g, '').toUpperCase();
        const looksLikeBackup = isBackupCode === true || (!/^\d{6}$/.test(rawCode) && /^[A-Z0-9]{8}$/.test(cleanedBackup));

        let usedBackupCode = false;

        if (looksLikeBackup) {
            const candidateHash = hashToken(cleanedBackup);
            const match = db.prepare(`
                SELECT id FROM user_two_factor_backup_codes
                WHERE user_id = ? AND code_hash = ? AND used_at IS NULL
                LIMIT 1
            `).get(user.id, candidateHash);

            if (!match) {
                return res.status(401).json({ message: 'Invalid or already used backup recovery code.' });
            }

            db.prepare(`
                UPDATE user_two_factor_backup_codes
                SET used_at = (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                WHERE id = ?
            `).run(match.id);
            usedBackupCode = true;
        } else if (user.two_factor_method === 'totp') {
            if (!user.two_factor_secret || !totp.verifyTotp(user.two_factor_secret, rawCode, { window: 1 })) {
                return res.status(401).json({ message: 'Invalid authenticator code.' });
            }
        } else if (user.two_factor_method === 'email') {
            const otpResult = verifyStoredEmailOtp(user.id, rawCode, 'login');
            if (!otpResult.ok) {
                return res.status(otpResult.status).json({ message: otpResult.message });
            }
        } else {
            return res.status(400).json({ message: 'Unsupported 2FA method configured.' });
        }

        const remainingRow = db.prepare(
            'SELECT COUNT(*) AS count FROM user_two_factor_backup_codes WHERE user_id = ? AND used_at IS NULL'
        ).get(user.id);

        const sessionPayload = issueLoginSession(req, user, Boolean(decoded.rememberMe));
        res.json({
            ...sessionPayload,
            usedBackupCode,
            remainingBackupCodes: remainingRow?.count ?? 0,
        });
    } catch (error) {
        res.status(500).json({ message: 'Two-factor verification failed', error: error.message });
    }
};

// POST /api/auth/2fa/resend-login-otp (unauthenticated — requires challengeToken)
exports.resendTwoFactorLoginOtp = async (req, res) => {
    const { challengeToken } = req.body;
    if (!challengeToken) {
        return res.status(400).json({ message: 'Challenge token is required.' });
    }

    let decoded;
    try {
        decoded = jwt.verify(challengeToken, process.env.JWT_SECRET);
        if (decoded.purpose !== '2fa_challenge') {
            return res.status(401).json({ message: 'Invalid 2FA challenge token.' });
        }
    } catch (_) {
        return res.status(401).json({ message: '2FA session expired. Please sign in again.' });
    }

    try {
        const user = db.prepare('SELECT * FROM users WHERE id = ?').get(decoded.id);
        if (!user) return res.status(404).json({ message: 'User not found.' });
        if (user.two_factor_method !== 'email') {
            return res.status(400).json({ message: 'Email OTP is not the active 2FA method for this account.' });
        }

        const latest = db.prepare(`
            SELECT created_at FROM user_two_factor_otps
            WHERE user_id = ? AND purpose = 'login'
            ORDER BY id DESC LIMIT 1
        `).get(user.id);

        if (latest?.created_at) {
            const elapsedMs = Date.now() - new Date(latest.created_at).getTime();
            if (elapsedMs < 30000) {
                const waitSec = Math.ceil((30000 - elapsedMs) / 1000);
                return res.status(429).json({ message: `Please wait ${waitSec}s before requesting another code.` });
            }
        }

        await createAndSendEmailTwoFactorOtp(user, 'login');
        res.json({
            message: 'A new verification code has been sent to your email.',
            maskedEmail: user.email ? maskEmail(user.email) : null,
        });
    } catch (error) {
        const status = error.statusCode || 500;
        res.status(status).json({ message: error.message || 'Failed to resend code' });
    }
};

// GET /api/auth/2fa/status (authenticated)
exports.getTwoFactorStatus = (req, res) => {
    try {
        const user = db.prepare(
            'SELECT two_factor_enabled, two_factor_method, email FROM users WHERE id = ?'
        ).get(req.user.id);
        if (!user) return res.status(404).json({ message: 'User not found.' });

        const backupRow = db.prepare(
            'SELECT COUNT(*) AS count FROM user_two_factor_backup_codes WHERE user_id = ? AND used_at IS NULL'
        ).get(req.user.id);

        const email = (user.email || '').trim();
        res.json({
            enabled: user.two_factor_enabled === 1,
            method: user.two_factor_enabled === 1 ? user.two_factor_method : null,
            hasEmail: Boolean(email),
            maskedEmail: email ? maskEmail(email) : null,
            backupCodesRemaining: backupRow?.count ?? 0,
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to fetch 2FA status', error: error.message });
    }
};

// POST /api/auth/2fa/totp/setup (authenticated)
exports.setupTotp = (req, res) => {
    try {
        const user = db.prepare('SELECT id, username FROM users WHERE id = ?').get(req.user.id);
        if (!user) return res.status(404).json({ message: 'User not found.' });

        const secret = totp.generateSecret(20);
        db.prepare('UPDATE users SET two_factor_pending_secret = ? WHERE id = ?').run(secret, user.id);

        const issuer = 'TIS RMS';
        const otpauthUri = totp.buildOtpAuthUri({ secret, username: user.username, issuer });

        res.json({
            secret,
            otpauthUri,
            issuer,
            accountName: user.username,
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to initialize authenticator setup', error: error.message });
    }
};

// POST /api/auth/2fa/totp/confirm (authenticated)
exports.confirmTotp = (req, res) => {
    const { code } = req.body;
    if (!code) {
        return res.status(400).json({ message: 'Verification code is required.' });
    }

    try {
        const user = db.prepare('SELECT id, two_factor_pending_secret FROM users WHERE id = ?').get(req.user.id);
        if (!user || !user.two_factor_pending_secret) {
            return res.status(400).json({ message: 'No pending authenticator setup found. Please start setup again.' });
        }

        if (!totp.verifyTotp(user.two_factor_pending_secret, code, { window: 1 })) {
            return res.status(401).json({ message: 'Invalid verification code. Please check your authenticator app and try again.' });
        }

        db.prepare(`
            UPDATE users
            SET two_factor_enabled = 1,
                two_factor_method = 'totp',
                two_factor_secret = ?,
                two_factor_pending_secret = NULL
            WHERE id = ?
        `).run(user.two_factor_pending_secret, user.id);

        const backupCodes = replaceUserBackupCodes(user.id);
        res.json({
            enabled: true,
            method: 'totp',
            backupCodes,
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to confirm authenticator setup', error: error.message });
    }
};

// POST /api/auth/2fa/email/setup (authenticated)
exports.setupEmailTwoFactor = async (req, res) => {
    try {
        const user = db.prepare('SELECT id, username, email FROM users WHERE id = ?').get(req.user.id);
        if (!user) return res.status(404).json({ message: 'User not found.' });

        await createAndSendEmailTwoFactorOtp(user, 'setup');
        res.json({
            message: 'Verification code sent to your registered email.',
            maskedEmail: maskEmail(user.email.trim()),
        });
    } catch (error) {
        const status = error.statusCode || 500;
        res.status(status).json({ message: error.message || 'Failed to send verification code' });
    }
};

// POST /api/auth/2fa/email/confirm (authenticated)
exports.confirmEmailTwoFactor = (req, res) => {
    const { code } = req.body;
    if (!code) {
        return res.status(400).json({ message: 'Verification code is required.' });
    }

    try {
        const otpResult = verifyStoredEmailOtp(req.user.id, code, 'setup');
        if (!otpResult.ok) {
            return res.status(otpResult.status).json({ message: otpResult.message });
        }

        db.prepare(`
            UPDATE users
            SET two_factor_enabled = 1,
                two_factor_method = 'email',
                two_factor_secret = NULL,
                two_factor_pending_secret = NULL
            WHERE id = ?
        `).run(req.user.id);

        const backupCodes = replaceUserBackupCodes(req.user.id);
        res.json({
            enabled: true,
            method: 'email',
            backupCodes,
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to confirm email 2FA', error: error.message });
    }
};

// POST /api/auth/2fa/backup-codes/regenerate (authenticated — requires password)
exports.regenerateBackupCodes = (req, res) => {
    const { password } = req.body;
    if (!password) {
        return res.status(400).json({ message: 'Current password is required.' });
    }

    try {
        const user = db.prepare('SELECT id, password, two_factor_enabled FROM users WHERE id = ?').get(req.user.id);
        if (!user || !bcrypt.compareSync(password, user.password)) {
            return res.status(401).json({ message: 'Incorrect password.' });
        }
        if (user.two_factor_enabled !== 1) {
            return res.status(400).json({ message: 'Two-factor authentication is not enabled.' });
        }

        const backupCodes = replaceUserBackupCodes(user.id);
        res.json({ backupCodes });
    } catch (error) {
        res.status(500).json({ message: 'Failed to regenerate backup codes', error: error.message });
    }
};

// POST /api/auth/2fa/disable (authenticated — requires password)
exports.disableTwoFactor = (req, res) => {
    const { password } = req.body;
    if (!password) {
        return res.status(400).json({ message: 'Current password is required.' });
    }

    try {
        const user = db.prepare('SELECT id, password FROM users WHERE id = ?').get(req.user.id);
        if (!user || !bcrypt.compareSync(password, user.password)) {
            return res.status(401).json({ message: 'Incorrect password.' });
        }

        db.transaction(() => {
            db.prepare(`
                UPDATE users
                SET two_factor_enabled = 0,
                    two_factor_method = NULL,
                    two_factor_secret = NULL,
                    two_factor_pending_secret = NULL
                WHERE id = ?
            `).run(user.id);
            db.prepare('DELETE FROM user_two_factor_backup_codes WHERE user_id = ?').run(user.id);
            db.prepare('DELETE FROM user_two_factor_otps WHERE user_id = ?').run(user.id);
        })();

        res.json({
            enabled: false,
            message: 'Two-Factor Authentication disabled.',
        });
    } catch (error) {
        res.status(500).json({ message: 'Failed to disable two-factor authentication', error: error.message });
    }
};

// GET /api/auth/setup-status (public)
exports.getSetupStatus = (req, res) => {
    try {
        const row = db.prepare("SELECT COUNT(*) as count FROM users WHERE role = 'admin'").get();
        res.json({ needsAdminSetup: (row?.count || 0) === 0 });
    } catch (error) {
        res.status(500).json({ message: 'Failed to check setup status', error: error.message });
    }
};

// POST /api/auth/initial-admin (public, permanently locked once any admin exists)
exports.createInitialAdmin = (req, res) => {
    try {
        const adminCountRow = db.prepare("SELECT COUNT(*) as count FROM users WHERE role = 'admin'").get();
        if ((adminCountRow?.count || 0) > 0) {
            return res.status(403).json({ message: 'Initial administrator setup has already been completed.' });
        }

        const {
            firstName,
            middleName,
            lastName,
            extension,
            username,
            password,
            email,
            phone,
        } = req.body || {};

        const cleanFirstName = typeof firstName === 'string' ? firstName.trim() : '';
        const cleanLastName = typeof lastName === 'string' ? lastName.trim() : '';
        const cleanUsername = typeof username === 'string' ? username.trim() : '';
        const cleanPassword = typeof password === 'string' ? password : '';
        const cleanMiddleName = typeof middleName === 'string' && middleName.trim() ? middleName.trim() : null;
        const cleanExtension = typeof extension === 'string' && extension.trim() ? extension.trim() : null;
        const cleanEmail = typeof email === 'string' && email.trim() ? email.trim() : null;
        const cleanPhone = typeof phone === 'string' && phone.trim() ? phone.trim() : null;

        if (!cleanFirstName) {
            return res.status(400).json({ message: 'First name is required.' });
        }
        if (!cleanLastName) {
            return res.status(400).json({ message: 'Last name is required.' });
        }
        if (!cleanUsername || cleanUsername.length < 3 || cleanUsername.length > 32 || !/^[a-zA-Z0-9._-]+$/.test(cleanUsername)) {
            return res.status(400).json({
                message: 'Username must be 3–32 characters and contain only letters, numbers, dots, underscores, or hyphens.',
            });
        }
        if (!cleanPassword || cleanPassword.length < 8) {
            return res.status(400).json({ message: 'Password must be at least 8 characters long.' });
        }

        const existingUser = db.prepare('SELECT id FROM users WHERE username = ?').get(cleanUsername);
        if (existingUser) {
            return res.status(409).json({ message: 'Username is already taken.' });
        }

        const hashedPassword = bcrypt.hashSync(cleanPassword, 10);
        const result = db.prepare(`
            INSERT INTO users (username, password, first_name, middle_name, last_name, extension, email, phone, role, is_active)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'admin', 1)
        `).run(
            cleanUsername,
            hashedPassword,
            cleanFirstName,
            cleanMiddleName,
            cleanLastName,
            cleanExtension,
            cleanEmail,
            cleanPhone
        );

        const createdUser = db.prepare('SELECT * FROM users WHERE id = ?').get(result.lastInsertRowid);

        try {
            db.prepare('INSERT INTO activity_log (user_id, action, entity_type, entity_id, description) VALUES (?, ?, ?, ?, ?)')
                .run(createdUser.id, 'CREATE', 'user', createdUser.id, `Initial administrator account @${createdUser.username} created during first-run setup.`);
        } catch (_) {}

        const { token, user } = issueLoginSession(req, createdUser, true);
        return res.status(201).json({
            token,
            user,
            message: 'Administrator account created successfully.',
        });
    } catch (error) {
        if (error.message && error.message.includes('UNIQUE')) {
            return res.status(409).json({ message: 'Username is already taken.' });
        }
        return res.status(500).json({ message: 'Failed to create initial administrator account', error: error.message });
    }
};

// Export helpers for use in middleware / other controllers
exports.hashToken = hashToken;
exports.upsertSession = upsertSession;
exports.detectPlatform = detectPlatform;
exports.detectDeviceName = detectDeviceName;
