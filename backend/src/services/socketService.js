const crypto = require('crypto');
const { Server } = require('socket.io');
const jwt = require('jsonwebtoken');

let io = null;

/**
 * Initializes Socket.IO on the given HTTP server.
 * Supports both WebSocket and polling transports with open CORS for LAN and Cloudflare tunnel clients.
 */
function initSocket(httpServer) {
    io = new Server(httpServer, {
        cors: {
            origin: '*',
            methods: ['GET', 'POST'],
            credentials: true,
        },
        transports: ['websocket', 'polling'],
        allowEIO3: true,
    });

    // Optional auth middleware: verifies JWT if supplied, but does not block connection
    io.use((socket, next) => {
        const token =
            socket.handshake.auth?.token ||
            socket.handshake.headers?.authorization?.replace(/^Bearer\s+/i, '');

        if (token && process.env.JWT_SECRET) {
            try {
                const decoded = jwt.verify(token, process.env.JWT_SECRET);
                socket.user = decoded;
                socket.tokenHash = crypto.createHash('sha256').update(token).digest('hex');
                socket.deviceId = socket.handshake.auth?.deviceId || null;
            } catch (err) {
                console.warn(`[Socket.IO] Token verification notice for socket ${socket.id}: ${err.message}`);
            }
        }
        next();
    });

    io.on('connection', (socket) => {
        const userDesc = socket.user ? `@${socket.user.username} (${socket.user.role})` : 'client';
        if (socket.user?.id) {
            socket.join(`user:${socket.user.id}`);
        }
        console.log(`[Socket.IO] Client connected: ${socket.id} [${userDesc}]`);

        socket.on('disconnect', (reason) => {
            console.log(`[Socket.IO] Client disconnected: ${socket.id} [${reason}]`);
        });
    });

    console.log('[Socket.IO] Real-time WebSocket server initialized successfully.');
    return io;
}

function getIO() {
    return io;
}

function broadcastEvent(eventName, payload) {
    if (!io) return;
    try {
        io.emit(eventName, payload);
    } catch (err) {
        console.error(`[Socket.IO] Failed to emit "${eventName}":`, err.message);
    }
}

// Real-Time Student Event Emitters
function emitStudentAdded(data) {
    broadcastEvent('student_added', data);
}

function emitStudentUpdated(data) {
    broadcastEvent('student_updated', data);
}

function emitStudentDeleted(data) {
    broadcastEvent('student_deleted', data);
}

// Real-Time Notification & Document Emitters
function emitNotificationCreated(data) {
    broadcastEvent('notification_created', data);
}

function emitDocumentChanged(data) {
    broadcastEvent('document_changed', data);
}

/**
 * Immediately notifies matching connected sockets for a user that their session
 * has been revoked (e.g., remote device sign-out, password reset, role change,
 * or account deactivation) and disconnects those sockets.
 */
function emitSessionRevoked({
    userId,
    revokedTokenHashes = [],
    revokedDeviceIds = [],
    keepTokenHash = null,
    reason = 'device_signed_out',
    message = 'This device was signed out from another device. Please sign in again.',
} = {}) {
    if (!io || !userId) return;
    try {
        const room = io.sockets.adapter.rooms.get(`user:${userId}`);
        if (!room || room.size === 0) return;

        const hashSet = new Set(revokedTokenHashes.filter(Boolean));
        const deviceSet = new Set(revokedDeviceIds.filter(Boolean));
        const revokeAll = hashSet.size === 0 && deviceSet.size === 0 && !keepTokenHash;

        for (const socketId of room) {
            const s = io.sockets.sockets.get(socketId);
            if (!s) continue;

            let matches = false;
            if (revokeAll) {
                matches = true;
            } else if (keepTokenHash) {
                matches = !s.tokenHash || s.tokenHash !== keepTokenHash;
            } else {
                if (s.tokenHash && hashSet.has(s.tokenHash)) matches = true;
                if (s.deviceId && deviceSet.has(s.deviceId)) matches = true;
            }

            if (matches) {
                s.emit('session_revoked', {
                    code: 'SESSION_REVOKED',
                    reason,
                    message,
                });
                setTimeout(() => {
                    try {
                        s.disconnect(true);
                    } catch (_) {}
                }, 250);
            }
        }
    } catch (err) {
        console.error('[Socket.IO] Failed to emit session_revoked:', err.message);
    }
}

module.exports = {
    initSocket,
    getIO,
    broadcastEvent,
    emitStudentAdded,
    emitStudentUpdated,
    emitStudentDeleted,
    emitNotificationCreated,
    emitDocumentChanged,
    emitSessionRevoked,
};
