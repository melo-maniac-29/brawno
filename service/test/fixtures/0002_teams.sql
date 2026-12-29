-- Team workouts. Only who may be in a session: what they do there is kept by its Durable Object.

-- Sessions started and tries at getting into one (by code or invitation) on a day (days since 1970),
-- for their own daily limits.
ALTER TABLE accounts ADD COLUMN team_day INTEGER NOT NULL DEFAULT 0;
ALTER TABLE accounts ADD COLUMN teams_today INTEGER NOT NULL DEFAULT 0;
ALTER TABLE accounts ADD COLUMN join_day INTEGER NOT NULL DEFAULT 0;
ALTER TABLE accounts ADD COLUMN joins_today INTEGER NOT NULL DEFAULT 0;
-- So that deleting the account and coming back gives no new day of them.
ALTER TABLE spent_writes ADD COLUMN teams INTEGER NOT NULL DEFAULT 0;
ALTER TABLE spent_writes ADD COLUMN joins INTEGER NOT NULL DEFAULT 0;

CREATE TABLE teams (
  id TEXT PRIMARY KEY,
  -- Null once the host's account is gone; the session goes on.
  host_id TEXT REFERENCES accounts (id) ON DELETE SET NULL,
  code TEXT NOT NULL UNIQUE,
  ends_at INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX teams_host ON teams (host_id);
CREATE INDEX teams_ends ON teams (ends_at);

-- One session at a time for each account.
CREATE TABLE team_members (
  account_id TEXT PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  team_id TEXT NOT NULL REFERENCES teams (id) ON DELETE CASCADE
) STRICT, WITHOUT ROWID;
CREATE INDEX team_members_team ON team_members (team_id);

-- Who the host removed, by the keyed hash of their sign-in, so that a new account does not get back in.
CREATE TABLE team_removed (
  team_id TEXT NOT NULL REFERENCES teams (id) ON DELETE CASCADE,
  key TEXT NOT NULL,
  PRIMARY KEY (team_id, key)
) STRICT, WITHOUT ROWID;

-- Invitations from the host.
CREATE TABLE team_invites (
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  team_id TEXT NOT NULL REFERENCES teams (id) ON DELETE CASCADE,
  PRIMARY KEY (account_id, team_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX team_invites_team ON team_invites (team_id);
