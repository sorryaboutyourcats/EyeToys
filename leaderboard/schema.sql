-- D1 schema for Steam Frame Eyes (Lane Racer) leaderboard

CREATE TABLE IF NOT EXISTS runs (
  run_id TEXT PRIMARY KEY,
  board TEXT NOT NULL,
  issued_at INTEGER NOT NULL,
  ip_hash TEXT NOT NULL,
  used INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_runs_issued
  ON runs (issued_at);

CREATE INDEX IF NOT EXISTS idx_runs_rate
  ON runs (ip_hash, issued_at);

CREATE TABLE IF NOT EXISTS scores (
  id TEXT PRIMARY KEY,
  board TEXT NOT NULL,
  name TEXT NOT NULL,
  time_s REAL NOT NULL,
  crashes INTEGER NOT NULL,
  total_s REAL NOT NULL,
  nip INTEGER NOT NULL DEFAULT 0,
  score INTEGER NOT NULL DEFAULT 0,
  manual INTEGER NOT NULL DEFAULT 0,
  leaps INTEGER NOT NULL DEFAULT 0,
  style TEXT NOT NULL DEFAULT '',
  version TEXT NOT NULL DEFAULT '',
  ip_hash TEXT NOT NULL DEFAULT '',
  hidden INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_scores_time
  ON scores (board, hidden, total_s ASC, time_s ASC);

CREATE INDEX IF NOT EXISTS idx_scores_manual
  ON scores (board, hidden, manual, total_s ASC, time_s ASC);

CREATE INDEX IF NOT EXISTS idx_scores_leaps
  ON scores (board, hidden, leaps DESC, total_s ASC, time_s ASC);

CREATE INDEX IF NOT EXISTS idx_scores_nip
  ON scores (board, hidden, score DESC, time_s ASC);

CREATE INDEX IF NOT EXISTS idx_scores_time_nip
  ON scores (board, hidden, total_s ASC, score DESC, time_s ASC);

CREATE INDEX IF NOT EXISTS idx_scores_rate
  ON scores (ip_hash, created_at);
