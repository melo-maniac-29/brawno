-- The first tables. Never edit a released migration: add the next number.
-- Times are milliseconds since 1970. `n` is a time-ordered number (ms * 1000 + random) that pages
-- lists without gaps; ids are random.

CREATE TABLE accounts (
  id TEXT PRIMARY KEY,
  -- Months since year 0 (year * 12 + month - 1) from which they are surely 18.
  adult_month INTEGER NOT NULL,
  tier TEXT NOT NULL DEFAULT 'free',
  -- A person has looked at a plan of theirs and listed it.
  trusted INTEGER NOT NULL DEFAULT 0,
  -- Kept by triggers, so that the limits below cost one row to check.
  following INTEGER NOT NULL DEFAULT 0,
  blocking INTEGER NOT NULL DEFAULT 0,
  -- How often this account wrote on write_day (days since 1970).
  write_day INTEGER NOT NULL DEFAULT 0,
  writes_today INTEGER NOT NULL DEFAULT 0,
  -- The same for signing in, which has an allowance of its own.
  signin_day INTEGER NOT NULL DEFAULT 0,
  signins_today INTEGER NOT NULL DEFAULT 0,
  handle TEXT UNIQUE,
  -- When the handle was taken, and how often one was taken in handle_month (year * 100 + month).
  handle_since INTEGER NOT NULL DEFAULT 0,
  handle_month INTEGER NOT NULL DEFAULT 0,
  handle_changes INTEGER NOT NULL DEFAULT 0,
  name TEXT NOT NULL DEFAULT '',
  line TEXT NOT NULL DEFAULT '',
  town TEXT NOT NULL DEFAULT '',
  links TEXT NOT NULL DEFAULT '[]',
  version INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
) STRICT;

-- Who can sign in to an account. Another provider can be added without changing accounts.
CREATE TABLE sign_ins (
  provider TEXT NOT NULL CHECK (provider IN ('google')),
  subject TEXT NOT NULL,
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  -- A keyed hash of provider and subject, to bar them when the account goes.
  key TEXT NOT NULL,
  PRIMARY KEY (provider, subject)
) STRICT, WITHOUT ROWID;
CREATE INDEX sign_ins_account ON sign_ins (account_id);

-- Who cannot make an account, so that the age rules and a removal cannot be got round by deleting or
-- trying again. Only a keyed hash of the sign-in: without the secret it names nobody.
CREATE TABLE barred (
  key TEXT PRIMARY KEY,
  reason TEXT NOT NULL CHECK (reason IN ('under_13', 'deleted_minor', 'removed')),
  -- Milliseconds. Null for ever.
  until INTEGER,
  -- For a deleted account under 18: the age it gets back.
  adult_month INTEGER
) STRICT, WITHOUT ROWID;
CREATE INDEX barred_until ON barred (until) WHERE until IS NOT NULL;

-- What a deleted account had used of that day's writes and sign-ins, under the same keyed hash as
-- `barred`, so that starting again gives no new ones. Gone the day after. Days since 1970.
CREATE TABLE spent_writes (
  key TEXT PRIMARY KEY,
  day INTEGER NOT NULL,
  writes INTEGER NOT NULL,
  sign_ins INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX spent_writes_day ON spent_writes (day);

-- Nonces that have signed in, until they would have run out anyway.
CREATE TABLE used_nonces (
  hash TEXT PRIMARY KEY,
  expires_at INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX used_nonces_expiry ON used_nonces (expires_at);

CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  expires_at INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX sessions_account ON sessions (account_id);
CREATE INDEX sessions_expiry ON sessions (expires_at);

-- Writes already done, so that sending one again does nothing.
CREATE TABLE writes (
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  -- A hash of the method, path and body: the same id cannot mean two things.
  request TEXT NOT NULL,
  at INTEGER NOT NULL,
  PRIMARY KEY (account_id, id)
) STRICT, WITHOUT ROWID;
CREATE INDEX writes_at ON writes (at);

CREATE TABLE follows (
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  other_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  n INTEGER NOT NULL UNIQUE,
  -- 0 when the follower was under 18: the other does not see it in their followers.
  shown INTEGER NOT NULL,
  PRIMARY KEY (account_id, other_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX follows_following ON follows (account_id, n);
CREATE INDEX follows_followers ON follows (other_id, shown, n);

CREATE TABLE blocks (
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  -- No reference: blocking an id of nobody is kept like any other, so that it tells nothing.
  other_id TEXT NOT NULL,
  n INTEGER NOT NULL UNIQUE,
  -- As they could be seen when blocking; empty if they could not.
  handle TEXT,
  name TEXT NOT NULL,
  PRIMARY KEY (account_id, other_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX blocks_mine ON blocks (account_id, n);
CREATE INDEX blocks_of_me ON blocks (other_id);

-- The fixed limits are part of the insert itself, so that requests made at once cannot pass them.
-- "limit reached" becomes the `too_many` answer. Asking again for what is already there is not one more.
CREATE TRIGGER follows_limit BEFORE INSERT ON follows
WHEN (SELECT following FROM accounts WHERE id = new.account_id) >= 2000
  AND NOT EXISTS (SELECT 1 FROM follows WHERE account_id = new.account_id AND other_id = new.other_id)
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;
CREATE TRIGGER follows_count AFTER INSERT ON follows BEGIN
  UPDATE accounts SET following = following + 1 WHERE id = new.account_id;
END;
CREATE TRIGGER follows_uncount AFTER DELETE ON follows BEGIN
  UPDATE accounts SET following = following - 1 WHERE id = old.account_id;
END;
CREATE TRIGGER blocks_limit BEFORE INSERT ON blocks
WHEN (SELECT blocking FROM accounts WHERE id = new.account_id) >= 2000
  AND NOT EXISTS (SELECT 1 FROM blocks WHERE account_id = new.account_id AND other_id = new.other_id)
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;
CREATE TRIGGER blocks_count AFTER INSERT ON blocks BEGIN
  UPDATE accounts SET blocking = blocking + 1 WHERE id = new.account_id;
END;
CREATE TRIGGER blocks_uncount AFTER DELETE ON blocks BEGIN
  UPDATE accounts SET blocking = blocking - 1 WHERE id = old.account_id;
END;

-- A handle that was used for 7 days is nobody else's for 90 days after it is given up. One used for
-- less is free at once, so that changing it again and again locks none.
CREATE TABLE held_handles (
  handle TEXT PRIMARY KEY,
  -- Who may take it back. Null when that account is gone.
  account_id TEXT,
  until INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX held_handles_until ON held_handles (until);
CREATE INDEX held_handles_account ON held_handles (account_id) WHERE account_id IS NOT NULL;
-- The message is that of a taken handle, which is what the caller is told.
CREATE TRIGGER handle_held BEFORE UPDATE OF handle ON accounts
WHEN EXISTS (SELECT 1 FROM held_handles WHERE handle = new.handle AND account_id IS NOT new.id AND until > unixepoch() * 1000)
BEGIN
  SELECT RAISE(ABORT, 'UNIQUE constraint failed: accounts.handle');
END;
-- A handle can be taken 3 times a month.
CREATE TRIGGER handle_often BEFORE UPDATE OF handle ON accounts
WHEN new.handle IS NOT NULL AND new.handle IS NOT old.handle AND old.handle_changes >= 3
  AND old.handle_month = CAST(strftime('%Y%m', 'now') AS INTEGER)
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;
CREATE TRIGGER handle_freed AFTER UPDATE OF handle ON accounts WHEN old.handle IS NOT new.handle BEGIN
  UPDATE accounts SET
    -- One taken back was used long enough before.
    handle_since = (unixepoch() - CASE WHEN EXISTS (SELECT 1 FROM held_handles
      WHERE handle = new.handle AND account_id = new.id AND until > unixepoch() * 1000)
      THEN 7 * 86400 ELSE 0 END) * 1000,
    handle_changes = CASE WHEN new.handle IS NULL THEN handle_changes
      WHEN handle_month = CAST(strftime('%Y%m', 'now') AS INTEGER) THEN handle_changes + 1 ELSE 1 END,
    handle_month = CASE WHEN new.handle IS NULL THEN handle_month ELSE CAST(strftime('%Y%m', 'now') AS INTEGER) END
  WHERE id = new.id;
  DELETE FROM held_handles WHERE handle = new.handle;
  INSERT OR REPLACE INTO held_handles (handle, account_id, until)
  SELECT old.handle, old.id, (unixepoch() + 90 * 86400) * 1000
  WHERE old.handle IS NOT NULL AND old.handle_since <= (unixepoch() - 7 * 86400) * 1000;
END;
CREATE TRIGGER account_gone AFTER DELETE ON accounts BEGIN
  DELETE FROM blocks WHERE other_id = old.id;
  UPDATE held_handles SET account_id = NULL WHERE account_id = old.id;
  INSERT OR REPLACE INTO held_handles (handle, account_id, until)
  SELECT old.handle, NULL, (unixepoch() + 90 * 86400) * 1000
  WHERE old.handle IS NOT NULL AND old.handle_since <= (unixepoch() - 7 * 86400) * 1000;
END;

CREATE TABLE plans (
  -- Not the row id: SQLite cannot seek an index to (uses, row id), and a page deep among plans with
  -- as many uses would read them all.
  n INTEGER NOT NULL UNIQUE,
  id TEXT NOT NULL UNIQUE,
  owner_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  status TEXT NOT NULL CHECK (status IN ('waiting', 'listed', 'hidden', 'rejected')),
  title TEXT NOT NULL,
  about TEXT NOT NULL,
  place TEXT NOT NULL,
  days INTEGER NOT NULL,
  file TEXT NOT NULL,
  -- What a list shows: the days and each exercise's seconds, so that lists need not read the file.
  card TEXT NOT NULL DEFAULT '{"week":[],"routines":[]}',
  uses INTEGER NOT NULL DEFAULT 0,
  version INTEGER NOT NULL DEFAULT 1,
  -- The version a person has looked at and let stand. Reports about it, or before it, hide nothing.
  judged INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
) STRICT;
CREATE INDEX plans_owner ON plans (owner_id, n);
-- 50 plans, of which 3 may wait for a person (a trusted author's are listed at once).
CREATE TRIGGER plans_limit BEFORE INSERT ON plans
WHEN NOT EXISTS (SELECT 1 FROM plans WHERE id = new.id)
  AND ((SELECT count(*) FROM plans WHERE owner_id = new.owner_id) >= 50
    OR (new.status = 'waiting'
      AND (SELECT count(*) FROM plans WHERE owner_id = new.owner_id AND status = 'waiting') >= 3))
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;
-- Browsing: the most trained with first, with each choice of filters.
CREATE INDEX plans_browse ON plans (uses, n) WHERE status = 'listed';
CREATE INDEX plans_browse_place ON plans (place, uses, n) WHERE status = 'listed';
CREATE INDEX plans_browse_days ON plans (days, uses, n) WHERE status = 'listed';
CREATE INDEX plans_browse_place_days ON plans (place, days, uses, n) WHERE status = 'listed';
CREATE INDEX plans_to_review ON plans (n) WHERE status IN ('waiting', 'hidden');

-- A hash of every id a plan has had, so that the id of one that is gone cannot be taken over by
-- another account: phones that had the plan would take the new one for it. Never removed.
CREATE TABLE used_plan_ids (
  hash TEXT PRIMARY KEY
) STRICT, WITHOUT ROWID;

CREATE TABLE plan_uses (
  plan_id TEXT NOT NULL REFERENCES plans (id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  PRIMARY KEY (plan_id, account_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX plan_uses_account ON plan_uses (account_id);
CREATE TRIGGER plan_uses_count AFTER INSERT ON plan_uses BEGIN
  UPDATE plans SET uses = uses + 1 WHERE id = new.plan_id;
END;
CREATE TRIGGER plan_uses_uncount AFTER DELETE ON plan_uses BEGIN
  UPDATE plans SET uses = uses - 1 WHERE id = old.plan_id;
END;

CREATE TABLE reports (
  n INTEGER PRIMARY KEY,
  reporter_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  plan_id TEXT REFERENCES plans (id) ON DELETE CASCADE,
  account_id TEXT REFERENCES accounts (id) ON DELETE CASCADE,
  reason TEXT NOT NULL,
  note TEXT NOT NULL,
  -- The plan's version that was reported; 0 for a profile.
  version INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  -- A person has looked. The report stays, so that the same account cannot report the same again.
  closed INTEGER NOT NULL DEFAULT 0,
  CHECK ((plan_id IS NULL) <> (account_id IS NULL)),
  UNIQUE (reporter_id, plan_id),
  UNIQUE (reporter_id, account_id)
) STRICT;
CREATE INDEX reports_plan ON reports (plan_id);
CREATE INDEX reports_reporter ON reports (reporter_id, created_at);
-- 20 reports a day.
CREATE TRIGGER reports_limit BEFORE INSERT ON reports
WHEN (SELECT count(*) FROM reports WHERE reporter_id = new.reporter_id AND created_at > new.created_at - 86400000) >= 20
  AND NOT EXISTS (SELECT 1 FROM reports WHERE reporter_id = new.reporter_id
    AND (plan_id = new.plan_id OR account_id = new.account_id))
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;
CREATE INDEX reports_account ON reports (account_id) WHERE account_id IS NOT NULL;
CREATE INDEX reports_open ON reports (n) WHERE closed = 0;

-- Text search over listed plans, kept by the triggers below. `tags` holds place and days, so that
-- the search itself can filter on them.
-- Marks (M*) stay inside words, so that Hindi and other scripts are not cut apart.
CREATE VIRTUAL TABLE plan_search USING fts5 (
  title, about, tags, prefix = '2 3', tokenize = "unicode61 categories 'L* N* Co M*'"
);
-- Without this, the words of a deleted plan stay in the index's pages until they happen to be merged.
INSERT INTO plan_search (plan_search, rank) VALUES ('secure-delete', 1);
CREATE TRIGGER plans_search_add AFTER INSERT ON plans WHEN new.status = 'listed' BEGIN
  INSERT INTO plan_search (rowid, title, about, tags)
  VALUES (new.n, new.title, new.about, 'p' || new.place || ' d' || new.days);
END;
CREATE TRIGGER plans_search_change AFTER UPDATE OF status, title, about, place, days ON plans BEGIN
  DELETE FROM plan_search WHERE rowid = old.n;
  INSERT INTO plan_search (rowid, title, about, tags)
  SELECT new.n, new.title, new.about, 'p' || new.place || ' d' || new.days WHERE new.status = 'listed';
END;
CREATE TRIGGER plans_search_remove AFTER DELETE ON plans BEGIN
  DELETE FROM plan_search WHERE rowid = old.n;
END;
