const SENSITIVE_KEY_PATTERN = /password|token|jwt|secret|authorization|otp/i;

function redactValue(value, seen = new WeakSet()) {
    if (value === null || value === undefined) return value;

    const valueType = typeof value;
    if (valueType === 'bigint') return value.toString();
    if (valueType !== 'object') return value;

    if (value instanceof Date) return value.toISOString();
    if (value instanceof RegExp) return value.toString();

    if (seen.has(value)) return '[Circular]';
    seen.add(value);

    if (value instanceof Error) {
        const serializedError = {
            name: value.name,
            message: value.message,
            stack: value.stack
        };
        for (const [k, v] of Object.entries(value)) {
            serializedError[k] = SENSITIVE_KEY_PATTERN.test(k)
                ? '[REDACTED]'
                : redactValue(v, seen);
        }
        return serializedError;
    }

    if (Array.isArray(value)) {
        return value.map((item) => redactValue(item, seen));
    }

    const sanitized = {};
    for (const [key, val] of Object.entries(value)) {
        if (SENSITIVE_KEY_PATTERN.test(key)) {
            sanitized[key] = '[REDACTED]';
        } else {
            sanitized[key] = redactValue(val, seen);
        }
    }
    return sanitized;
}

function writeLog(level, message, metadata) {
    const entry = {
        timestamp: new Date().toISOString(),
        level,
        message: typeof message === 'string' ? message : String(message)
    };

    if (metadata !== undefined) {
        entry.metadata = redactValue(metadata);
    }

    const line = `${JSON.stringify(entry)}\n`;
    if (level === 'error' || level === 'warn') {
        process.stderr.write(line);
    } else {
        process.stdout.write(line);
    }
}

function info(message, metadata) {
    writeLog('info', message, metadata);
}

function warn(message, metadata) {
    writeLog('warn', message, metadata);
}

function error(message, metadata) {
    writeLog('error', message, metadata);
}

module.exports = { info, warn, error };
