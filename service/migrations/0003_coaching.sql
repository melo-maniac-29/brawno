-- Personal trainers. Only the relation and what a trainer's list shows are kept here: the client's
-- training is in a Durable Object of their own. 0002 is the team workouts'.

-- Kept by the triggers below.
ALTER TABLE accounts ADD COLUMN clients INTEGER NOT NULL DEFAULT 0;

-- One trainer for each client. A move to another, by a gym or anyone, is a new relation that the
-- client accepts: what is shared and the client's store both belong to one relation.
CREATE TABLE coaching (
  client_id TEXT PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  trainer_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  -- Orders by time, so it also tells a new relation from an old one.
  n INTEGER NOT NULL UNIQUE,
  -- Grows when what is shared changes.
  rev INTEGER NOT NULL DEFAULT 1,
  from_ms INTEGER NOT NULL,
  history INTEGER NOT NULL,
  weight INTEGER NOT NULL,
  notes INTEGER NOT NULL,
  -- The summary for the trainer's list: a copy of what the client's object knows.
  last_ms INTEGER,
  week_of TEXT,
  planned INTEGER NOT NULL DEFAULT 0,
  done INTEGER NOT NULL DEFAULT 0,
  CHECK (client_id <> trainer_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX coaching_trainer ON coaching (trainer_id, n);

-- No trainer can have more than 200 clients, however requests race.
CREATE TRIGGER coaching_limit BEFORE INSERT ON coaching
WHEN (SELECT clients FROM accounts WHERE id = new.trainer_id) >= 200
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;
CREATE TRIGGER coaching_count AFTER INSERT ON coaching BEGIN
  UPDATE accounts SET clients = clients + 1 WHERE id = new.trainer_id;
END;

-- A client's store still to be emptied: noted by the same statement that ends the relation, however
-- it ends, so that a failure afterwards is made good later.
CREATE TABLE coach_wipe (
  client_id TEXT PRIMARY KEY,
  n INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE TRIGGER coaching_gone AFTER DELETE ON coaching BEGIN
  UPDATE accounts SET clients = clients - 1 WHERE id = old.trainer_id;
  INSERT INTO coach_wipe (client_id, n) VALUES (old.client_id, old.n)
  ON CONFLICT (client_id) DO UPDATE SET n = max(n, excluded.n);
END;

CREATE TABLE coach_invites (
  code TEXT PRIMARY KEY,
  trainer_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  -- Null for a code anyone can use once.
  client_id TEXT REFERENCES accounts (id) ON DELETE CASCADE,
  expires_at INTEGER NOT NULL,
  UNIQUE (trainer_id, client_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX coach_invites_client ON coach_invites (client_id) WHERE client_id IS NOT NULL;
CREATE INDEX coach_invites_expiry ON coach_invites (expires_at);
-- 20 open at once. Renewing the one for a person is not one more.
CREATE TRIGGER coach_invites_limit BEFORE INSERT ON coach_invites
WHEN (SELECT count(*) FROM coach_invites WHERE trainer_id = new.trainer_id AND expires_at > unixepoch() * 1000) >= 20
  AND NOT EXISTS (SELECT 1 FROM coach_invites WHERE trainer_id = new.trainer_id AND client_id = new.client_id)
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;

-- Ended relations whose trainer may keep what their phone already has.
CREATE TABLE coach_kept (
  client_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  trainer_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  n INTEGER NOT NULL,
  PRIMARY KEY (client_id, trainer_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX coach_kept_trainer ON coach_kept (trainer_id, n);

-- Items sent to a store on a day (days since 1970), under the keyed hash of the sign-in, so that a new
-- account does not get a new day. Gone the day after.
CREATE TABLE coach_sent (
  key TEXT PRIMARY KEY,
  day INTEGER NOT NULL,
  items INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX coach_sent_day ON coach_sent (day);
