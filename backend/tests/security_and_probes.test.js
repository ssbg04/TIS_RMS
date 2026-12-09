'use strict';

const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const Module = require('node:module');
const os = require('node:os');
const path = require('node:path');

const totp = require('../src/utils/totp');
const emailVerifier = require('../src/services/emailVerifier');
const fileSecurity = require('../src/utils/fileSecurity');

/**
 * Minimal HS256 JWT fallback used only when node_modules/jsonwebtoken is not
 * installed (e.g., lightweight CI without `npm ci`).
 */
function createFallbackJwt() {
    const b64url = (input) =>
        Buffer.from(input)
            .toString('base64')
            .replace(/=/g, '')
            .replace(/\+/g, '-')
            .replace(/\//g, '_');

    const sign = (payload, secret) => {
        const header = b64url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
        const body = b64url(JSON.stringify(payload));
        const sig = crypto
            .createHmac('sha256', secret)
            .update(`${header}.${body}`)
            .digest('base64')
            .replace(/=/g, '')
            .replace(/\+/g, '-')
            .replace(/\//g, '_');
        return `${header}.${body}.${sig}`;
    };

    const verify = (token, secret, cb) => {
        try {
            const parts = String(token).split('.');
            if (parts.length !== 3) {
                return cb(new Error('jwt malformed'));
            }
            const [header, body, sig] = parts;
            const expected = crypto
                .createHmac('sha256', secret)
                .update(`${header}.${body}`)
                .digest('base64')
                .replace(/=/g, '')
                .replace(/\+/g, '-')
                .replace(/\//g, '_');
            const sigBuf = Buffer.from(sig);
            const expBuf = Buffer.from(expected);
            if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
                return cb(new Error('invalid signature'));
            }
            const decoded = JSON.parse(Buffer.from(body, 'base64url').toString('utf8'));
            return cb(null, decoded);
        } catch (err) {
            return cb(err);
        }
    };

    return { sign, verify };
}

/**
 * Loads `backend/src/middleware/auth.js` in isolation without opening SQLite
 * or requiring external packages when running without node_modules.
 */
function loadAuthMiddlewareIsolated() {
    process.env.JWT_SECRET = process.env.JWT_SECRET || 'tis-rms-unit-test-secret';

    const dbModulePath = path.resolve(__dirname, '../src/config/db.js');
    const authModulePath = path.resolve(__dirname, '../src/middleware/auth.js');

    const mockDb = {
        prepare: () => ({
            get: () => null,
        }),
    };

    require.cache[dbModulePath] = {
        id: dbModulePath,
        filename: dbModulePath,
        loaded: true,
        exports: mockDb,
    };
    delete require.cache[authModulePath];

    let jwtImpl;
    const originalLoad = Module._load;
    Module._load = function patchedLoad(request, parent, isMain) {
        if (request === 'dotenv') {
            return { config: () => ({ parsed: {} }) };
        }
        if (request === 'jsonwebtoken') {
            try {
                jwtImpl = originalLoad.call(this, request, parent, isMain);
                return jwtImpl;
            } catch (err) {
                if (err && err.code === 'MODULE_NOT_FOUND') {
                    jwtImpl = createFallbackJwt();
                    return jwtImpl;
                }
                throw err;
            }
        }
        return originalLoad.call(this, request, parent, isMain);
    };

    try {
        const auth = require(authModulePath);
        return { auth, jwtImpl };
    } finally {
        Module._load = originalLoad;
    }
}

function createMockRes() {
    return {
        statusCode: 200,
        body: null,
        status(code) {
            this.statusCode = code;
            return this;
        },
        json(payload) {
            this.body = payload;
            return this;
        },
    };
}

describe('TOTP utility (backend/src/utils/totp.js)', () => {
    it('generates unique 32-character Base32 secrets', () => {
        const secretA = totp.generateSecret();
        const secretB = totp.generateSecret();

        assert.equal(secretA.length, 32);
        assert.match(secretA, /^[A-Z2-7]{32}$/);
        assert.notEqual(secretA, secretB);
    });

    it('generates deterministic 6-digit TOTP codes and verifies valid/invalid tokens', () => {
        const secret = 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP';
        const fixedTime = 1_700_000_000_000;

        const code = totp.generateTotp(secret, { timestampMs: fixedTime });
        assert.match(code, /^\d{6}$/);
        assert.equal(code, totp.generateTotp(secret, { timestampMs: fixedTime }));

        // Exact step matches
        assert.equal(totp.verifyTotp(secret, code, { timestampMs: fixedTime }), true);

        // Adjacent time step within window=1 matches
        const prevStepCode = totp.generateTotp(secret, { timestampMs: fixedTime, windowOffset: -1 });
        assert.equal(totp.verifyTotp(secret, prevStepCode, { timestampMs: fixedTime, window: 1 }), true);

        // Far-off time step fails
        const farStepCode = totp.generateTotp(secret, { timestampMs: fixedTime, windowOffset: 5 });
        if (farStepCode !== code) {
            assert.equal(totp.verifyTotp(secret, farStepCode, { timestampMs: fixedTime, window: 1 }), false);
        }

        // Wrong code and malformed inputs fail
        const wrongCode = code === '000000' ? '111111' : '000000';
        assert.equal(totp.verifyTotp(secret, wrongCode, { timestampMs: fixedTime }), false);
        assert.equal(totp.verifyTotp(secret, '123', { timestampMs: fixedTime }), false);
        assert.equal(totp.verifyTotp('', code, { timestampMs: fixedTime }), false);
    });

    it('builds valid otpauth URI and formatted backup codes', () => {
        const secret = 'JBSWY3DPEHPK3PXP';
        const uri = totp.buildOtpAuthUri({ secret, username: 'admin@tis.edu', issuer: 'TIS RMS' });
        assert.ok(uri.startsWith('otpauth://totp/TIS%20RMS:admin%40tis.edu?'));
        assert.ok(uri.includes(`secret=${secret}`));

        const codes = totp.generateBackupCodes(6);
        assert.equal(codes.length, 6);
        for (const c of codes) {
            assert.match(c, /^[A-Z2-9]{4}-[A-Z2-9]{4}$/);
        }
    });
});

describe('Email verifier (backend/src/services/emailVerifier.js)', () => {
    it('accepts syntactically valid standard and display-name emails offline', async () => {
        const res1 = await emailVerifier.validateEmailMEV('registrar@school.edu.ph', { checkMx: false });
        assert.equal(res1.valid, true);

        const res2 = await emailVerifier.validateEmailMEV('Juan Dela Cruz <juan.delacruz@example.org>', { checkMx: false });
        assert.equal(res2.valid, true);
    });

    it('rejects empty and malformed email addresses', async () => {
        for (const bad of ['', '   ', 'not-an-email', 'missing-domain@', '@missing-user.com', 'user@nodot']) {
            const res = await emailVerifier.validateEmailMEV(bad, { checkMx: false });
            assert.equal(res.valid, false, `Expected "${bad}" to be rejected`);
        }
    });

    it('rejects known disposable email domains', async () => {
        for (const disposable of ['student@mailinator.com', 'test@yopmail.com', 'user@10minutemail.com']) {
            const res = await emailVerifier.validateEmailMEV(disposable, { checkMx: false });
            assert.equal(res.valid, false, `Expected disposable "${disposable}" to be rejected`);
            assert.match(res.reason, /disposable/i);
        }
    });

    it('parses comma-separated and array recipient lists', () => {
        assert.deepEqual(
            emailVerifier.parseRecipientEmails('Alice <a@example.com>, b@example.com'),
            ['a@example.com', 'b@example.com']
        );
        assert.deepEqual(
            emailVerifier.parseRecipientEmails(['a@example.com', 'Bob <b@example.com>']),
            ['a@example.com', 'b@example.com']
        );
    });
});

describe('Auth middleware (backend/src/middleware/auth.js)', () => {
    const { auth, jwtImpl } = loadAuthMiddlewareIsolated();

    it('returns 401 when Authorization header is missing or null', () => {
        const req = { headers: {}, query: {} };
        const res = createMockRes();
        let nextCalled = false;

        auth.authenticateToken(req, res, () => { nextCalled = true; });

        assert.equal(res.statusCode, 401);
        assert.equal(nextCalled, false);

        const reqNull = { headers: { authorization: 'Bearer null' }, query: {} };
        const resNull = createMockRes();
        auth.authenticateToken(reqNull, resNull, () => { nextCalled = true; });
        assert.equal(resNull.statusCode, 401);
        assert.equal(nextCalled, false);
    });

    it('rejects an invalid or tampered JWT token', () => {
        const req = {
            headers: { authorization: 'Bearer invalid.jwt.token' },
            query: {},
        };
        const res = createMockRes();
        let nextCalled = false;

        auth.authenticateToken(req, res, () => { nextCalled = true; });

        assert.equal(res.statusCode, 403);
        assert.equal(nextCalled, false);
        assert.match(res.body.message, /invalid or expired/i);
    });

    it('allows a validly signed M2M system token', () => {
        const token = jwtImpl.sign(
            { id: 'SYSTEM', username: 'server-manager', role: 'admin', isSystem: true },
            process.env.JWT_SECRET
        );
        const req = {
            headers: { authorization: `Bearer ${token}` },
            query: {},
        };
        const res = createMockRes();
        let nextCalled = false;

        auth.authenticateToken(req, res, () => { nextCalled = true; });

        assert.equal(nextCalled, true);
        assert.equal(req.user.role, 'admin');
        assert.equal(req.user.isSystem, true);
    });

    it('authorizeRoles("admin") rejects teacher with 403 and allows admin', () => {
        const adminOnly = auth.authorizeRoles('admin');

        const teacherReq = { user: { id: 2, role: 'teacher' } };
        const teacherRes = createMockRes();
        let teacherNext = false;
        adminOnly(teacherReq, teacherRes, () => { teacherNext = true; });
        assert.equal(teacherRes.statusCode, 403);
        assert.equal(teacherNext, false);

        const adminReq = { user: { id: 1, role: 'admin' } };
        const adminRes = createMockRes();
        let adminNext = false;
        adminOnly(adminReq, adminRes, () => { adminNext = true; });
        assert.equal(adminNext, true);
    });
});

describe('File security helpers (backend/src/utils/fileSecurity.js)', () => {
    let tmpDir;

    before(() => {
        tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tis-rms-filesec-'));
    });

    after(() => {
        if (tmpDir && fs.existsSync(tmpDir)) {
            fs.rmSync(tmpDir, { recursive: true, force: true });
        }
    });

    it('enforces allowed document and OCR extensions and MIME types', () => {
        assert.equal(fileSecurity.ALLOWED_DOCUMENT_EXTENSIONS.has('.pdf'), true);
        assert.equal(fileSecurity.ALLOWED_DOCUMENT_EXTENSIONS.has('.docx'), true);
        assert.equal(fileSecurity.ALLOWED_DOCUMENT_EXTENSIONS.has('.exe'), false);
        assert.equal(fileSecurity.ALLOWED_DOCUMENT_EXTENSIONS.has('.svg'), false);

        assert.equal(fileSecurity.ALLOWED_DOCUMENT_MIME_TYPES.has('application/pdf'), true);
        assert.equal(fileSecurity.ALLOWED_DOCUMENT_MIME_TYPES.has('image/png'), true);
        assert.equal(fileSecurity.ALLOWED_DOCUMENT_MIME_TYPES.has('application/x-msdownload'), false);
        assert.equal(fileSecurity.ALLOWED_DOCUMENT_MIME_TYPES.has('image/svg+xml'), false);

        assert.equal(fileSecurity.ALLOWED_OCR_EXTENSIONS.has('.webp'), true);
        assert.equal(fileSecurity.ALLOWED_OCR_MIME_TYPES.has('image/webp'), true);
    });

    it('verifies valid file magic bytes and rejects spoofed extensions', () => {
        const writeSample = (name, buf) => {
            const p = path.join(tmpDir, name);
            fs.writeFileSync(p, buf);
            return p;
        };

        const validPdf = writeSample('valid.pdf', Buffer.from('%PDF-1.7\n%test'));
        const spoofedPdf = writeSample('spoofed.pdf', Buffer.from([0x4D, 0x5A, 0x90, 0x00, 0x03, 0x00])); // PE/MZ exe
        const validPng = writeSample('valid.png', Buffer.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]));
        const validJpg = writeSample('valid.jpg', Buffer.from([0xFF, 0xD8, 0xFF, 0xE0, 0x00]));
        const validDocx = writeSample('valid.docx', Buffer.from([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00]));
        const validWebp = writeSample('valid.webp', Buffer.from('RIFF\x00\x00\x00\x00WEBP'));

        assert.equal(fileSecurity.verifyFileMagicBytes(validPdf, '.pdf'), true);
        assert.equal(fileSecurity.verifyFileMagicBytes(spoofedPdf, '.pdf'), false);
        assert.equal(fileSecurity.verifyFileMagicBytes(validPng, '.png'), true);
        assert.equal(fileSecurity.verifyFileMagicBytes(validJpg, '.jpg'), true);
        assert.equal(fileSecurity.verifyFileMagicBytes(validDocx, '.docx'), true);
        assert.equal(fileSecurity.verifyFileMagicBytes(validWebp, '.webp'), true);

        // Unsupported extension or missing file returns false
        assert.equal(fileSecurity.verifyFileMagicBytes(validPdf, '.exe'), false);
        assert.equal(fileSecurity.verifyFileMagicBytes(path.join(tmpDir, 'missing.pdf'), '.pdf'), false);
    });
});
