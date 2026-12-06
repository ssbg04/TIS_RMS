'use strict';
const dns = require('dns').promises;

const EMAIL_REGEX = /^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$/;

const DISPOSABLE_DOMAINS = new Set([
    'mailinator.com', 'guerrillamail.com', 'guerrillamail.net', 'guerrillamail.org',
    'yopmail.com', 'yopmail.fr', '10minutemail.com', '10minutemail.net',
    'tempmail.com', 'temp-mail.org', 'temp-mail.io', 'throwawaymail.com',
    'sharklasers.com', 'getnada.com', 'trashmail.com', 'trashmail.net',
    'fakeinbox.com', 'dispostable.com', 'maildrop.cc', 'mintemail.com',
    'mohmal.com', 'emailondeck.com', 'burnermail.io', 'mailsac.com'
]);

/**
 * Extracts a clean email address from string formats such as:
 * - "user@example.com"
 * - "First Last <user@example.com>"
 */
function extractEmail(to) {
    if (!to || typeof to !== 'string') return null;
    const match = to.match(/<([^>]+)>/);
    if (match) return match[1].trim();
    return to.trim();
}

/**
 * Zero-signup native email validator (syntax + disposable blocklist + live DNS MX lookup).
 */
async function validateEmailNative(clean, { checkMx = true } = {}) {
    if (!clean || !EMAIL_REGEX.test(clean)) {
        return { valid: false, reason: 'Invalid email address format' };
    }

    const domain = clean.split('@')[1].toLowerCase();
    if (DISPOSABLE_DOMAINS.has(domain)) {
        return { valid: false, reason: 'Disposable email addresses are not allowed' };
    }

    if (!checkMx) {
        return { valid: true, reason: 'valid', details: { provider: 'native-syntax' } };
    }

    try {
        const mxPromise = dns.resolveMx(domain);
        const timeoutPromise = new Promise((_, reject) =>
            setTimeout(() => reject(new Error('DNS_TIMEOUT')), 5000)
        );
        const mxRecords = await Promise.race([mxPromise, timeoutPromise]);

        if (!Array.isArray(mxRecords) || mxRecords.length === 0) {
            return { valid: false, reason: `Domain '${domain}' has no mail servers (MX records)` };
        }
        return { valid: true, reason: 'valid', details: { provider: 'native-dns-mx', mx: mxRecords.length } };
    } catch (err) {
        if (err.code === 'ENOTFOUND' || err.code === 'ENODATA' || err.code === 'NXDOMAIN') {
            return { valid: false, reason: `Domain '${domain}' cannot receive emails (${err.code})` };
        }
        // Offline / DNS timeout: allow gracefully so local/offline setups aren't blocked
        console.warn('[EmailVerifier] DNS MX check skipped:', err.message);
        return { valid: true, reason: 'DNS check unavailable – syntax valid' };
    }
}

/**
 * Native Email Validator (syntax + disposable domain blocklist + live DNS MX lookup).
 * Returns { valid: bool, reason: string, details?: object } — never throws.
 */
const validateEmailMEV = async (email, options = {}) => {
    if (!email || !email.trim()) {
        return { valid: false, reason: 'Email is empty' };
    }

    const clean = extractEmail(email);
    return validateEmailNative(clean, options);
};

/**
 * Parses and extracts clean email addresses from a string or array of recipients.
 * Handles formats: "user@example.com", "John Doe <user@example.com>", "u1@e.com, u2@e.com", ['u1@e.com', ...]
 */
function parseRecipientEmails(to) {
    if (!to) return [];
    const list = Array.isArray(to) ? to : String(to).split(',');
    return list.map(item => extractEmail(item)).filter(Boolean);
}

module.exports = {
    validateEmailMEV,
    validateEmailQEV: validateEmailMEV, // Backward compatibility
    extractEmail,
    parseRecipientEmails,
};
