const Database = require('better-sqlite3');
const path = require('path');
const fs = require('fs');
require('dotenv').config();

const dbPath = process.env.DB_PATH || './data/tis_rms.db';
const dbDir = path.dirname(dbPath);

if (!fs.existsSync(dbDir)) {
    fs.mkdirSync(dbDir, { recursive: true });
}

const dbOptions = process.env.VERBOSE_SQL === 'true' ? { verbose: console.log } : {};
const db = new Database(dbPath, dbOptions);
db.pragma('foreign_keys = ON');

module.exports = db;
