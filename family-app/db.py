import sqlite3
import os
import json
from datetime import datetime

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.join(BASE_DIR, "data")
DB_PATH = os.path.join(DATA_DIR, "family.db")

PERMS = [
    "view_tree",
    "view_contacts",
    "chat_global",
    "chat_subclan",
    "create_invites",
    "manage_members",
    "manage_roles",
    "manage_subclans",
    "import_data",
    "edit_persons",
]

ROLE_PERMS = {
    "admin": PERMS,
    "council": [
        "view_tree", "view_contacts", "chat_global", "chat_subclan",
        "create_invites", "manage_members",
    ],
    "member": ["view_tree", "chat_global", "chat_subclan"],
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS persons (
    id TEXT PRIMARY KEY,
    full_name TEXT DEFAULT '',
    given_names TEXT DEFAULT '',
    surname_now TEXT DEFAULT '',
    surname_at_birth TEXT DEFAULT '',
    nickname TEXT DEFAULT '',
    gender TEXT DEFAULT '',
    deceased TEXT DEFAULT '',
    father_id TEXT DEFAULT '',
    mother_id TEXT DEFAULT '',
    partner_id TEXT DEFAULT '',
    partner_name TEXT DEFAULT '',
    birth_year TEXT DEFAULT '',
    birth_place TEXT DEFAULT '',
    death_place TEXT DEFAULT '',
    bio TEXT DEFAULT '',
    mobile TEXT DEFAULT '',
    email TEXT DEFAULT '',
    address TEXT DEFAULT '',
    profession TEXT DEFAULT '',
    name_norm TEXT DEFAULT '',
    name_key TEXT DEFAULT '',
    aliases TEXT DEFAULT '[]',
    sub_clan_id INTEGER,
    root_distance INTEGER,
    swap_fixed INTEGER DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_persons_name_norm ON persons(name_norm);
CREATE INDEX IF NOT EXISTS idx_persons_name_key ON persons(name_key);
CREATE INDEX IF NOT EXISTS idx_persons_father ON persons(father_id);
CREATE INDEX IF NOT EXISTS idx_persons_mother ON persons(mother_id);
CREATE INDEX IF NOT EXISTS idx_persons_subclan ON persons(sub_clan_id);

CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT UNIQUE NOT NULL,
    password_hash TEXT NOT NULL,
    person_id TEXT,
    role TEXT DEFAULT 'member',
    perms TEXT DEFAULT '[]',
    status TEXT DEFAULT 'active',
    created_at TEXT,
    last_login TEXT
);

CREATE TABLE IF NOT EXISTS invite_codes (
    token TEXT PRIMARY KEY,
    person_id TEXT NOT NULL,
    created_by INTEGER,
    created_at TEXT,
    expires_at TEXT,
    attempts INTEGER DEFAULT 0,
    status TEXT DEFAULT 'pending',
    quiz TEXT DEFAULT '[]',
    used_by INTEGER,
    used_at TEXT
);

CREATE TABLE IF NOT EXISTS sub_clans (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    anchor_person_id TEXT,
    parent_id INTEGER,
    council_user_id INTEGER,
    description TEXT DEFAULT ''
);

CREATE TABLE IF NOT EXISTS channels (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    key TEXT UNIQUE NOT NULL,
    name TEXT NOT NULL,
    sub_clan_id INTEGER,
    kind TEXT DEFAULT 'subclan'
);

CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    channel_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    body TEXT NOT NULL,
    created_at TEXT,
    deleted INTEGER DEFAULT 0
);

CREATE TABLE IF NOT EXISTS events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    body TEXT DEFAULT '',
    event_date TEXT DEFAULT '',
    place TEXT DEFAULT '',
    created_by INTEGER,
    created_at TEXT
);

CREATE TABLE IF NOT EXISTS import_batches (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    filename TEXT,
    imported_at TEXT,
    stats TEXT DEFAULT '{}'
);

CREATE TABLE IF NOT EXISTS change_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    batch_id INTEGER,
    kind TEXT,
    person_id TEXT,
    detail TEXT,
    created_at TEXT
);
"""


def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def init_schema(conn):
    conn.executescript(SCHEMA)
    conn.commit()


def now():
    return datetime.utcnow().isoformat(timespec="seconds")


def perms_of(user):
    extra = json.loads(user["perms"] or "[]")
    base = set(ROLE_PERMS.get(user["role"], []))
    base.update(extra)
    return base


def has_perm(user, perm):
    return user is not None and (user["role"] == "admin" or perm in perms_of(user))
