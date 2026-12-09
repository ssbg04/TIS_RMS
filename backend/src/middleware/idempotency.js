const MAX_KEY_LENGTH = 128;

function idempotencyMiddleware({ ttlMs = 10 * 60 * 1000 } = {}) {
    const cache = new Map();
    const inFlight = new Set();

    const pruneIntervalMs = Math.max(1000, Math.min(ttlMs, 60 * 1000));
    const timer = setInterval(() => {
        const now = Date.now();
        for (const [key, entry] of cache.entries()) {
            if (entry.expiresAt <= now) {
                cache.delete(key);
            }
        }
    }, pruneIntervalMs);
    if (typeof timer.unref === 'function') {
        timer.unref();
    }

    return function idempotencyHandler(req, res, next) {
        if (req.method !== 'POST') {
            return next();
        }

        const rawKey = req.get('Idempotency-Key');
        if (typeof rawKey !== 'string') {
            return next();
        }

        const key = rawKey.trim();
        if (!key) {
            return next();
        }

        if (key.length > MAX_KEY_LENGTH) {
            return res.status(400).json({
                message: `Idempotency-Key header must not exceed ${MAX_KEY_LENGTH} characters.`
            });
        }

        const cacheKey = `${req.user?.id || req.ip}:${req.method}:${req.originalUrl}:${key}`;
        const now = Date.now();
        const cached = cache.get(cacheKey);

        if (cached) {
            if (cached.expiresAt > now) {
                res.setHeader('X-Idempotent-Replayed', 'true');
                return res.status(cached.statusCode).json(cached.body);
            }
            cache.delete(cacheKey);
        }

        if (inFlight.has(cacheKey)) {
            return res.status(409).json({
                message: 'Duplicate request is already being processed.'
            });
        }

        inFlight.add(cacheKey);

        const releaseInFlight = () => {
            inFlight.delete(cacheKey);
        };

        res.once('finish', releaseInFlight);
        res.once('close', releaseInFlight);

        const origJson = res.json.bind(res);
        res.json = (body) => {
            if (res.statusCode >= 200 && res.statusCode < 300) {
                cache.set(cacheKey, {
                    statusCode: res.statusCode,
                    body,
                    expiresAt: Date.now() + ttlMs
                });
            }
            releaseInFlight();
            return origJson(body);
        };

        return next();
    };
}

module.exports = { idempotencyMiddleware };
