PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS admins (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS support_sessions (
  id TEXT PRIMARY KEY,
  code_hash TEXT NOT NULL,
  status TEXT NOT NULL CHECK(status IN ('Waiting','Active','Ended','Expired','Failed')),
  customer_username TEXT,
  note TEXT,
  technician_id TEXT NOT NULL,
  technician_email TEXT NOT NULL,
  created_at TEXT NOT NULL,
  code_expires_at TEXT NOT NULL,
  activated_at TEXT,
  expires_at TEXT,
  ended_at TEXT,
  end_reason TEXT,
  app_device_id TEXT,
  gateway_ip TEXT,
  consent_at TEXT,
  app_token_hash TEXT,
  browser_token_hash TEXT,
  failed_attempts INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_sessions_created ON support_sessions(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_sessions_status ON support_sessions(status);
CREATE INDEX IF NOT EXISTS idx_sessions_code_hash ON support_sessions(code_hash);

CREATE TABLE IF NOT EXISTS audit_events (
  id TEXT PRIMARY KEY,
  session_id TEXT,
  actor_type TEXT NOT NULL,
  actor_id TEXT,
  event_type TEXT NOT NULL,
  detail TEXT,
  created_at TEXT NOT NULL,
  FOREIGN KEY(session_id) REFERENCES support_sessions(id)
);
CREATE INDEX IF NOT EXISTS idx_audit_session ON audit_events(session_id, created_at DESC);
