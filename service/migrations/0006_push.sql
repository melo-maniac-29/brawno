-- Messages through Google (src/push.rs): where each phone is reached. Nothing of a message is kept.

CREATE TABLE push_tokens (
  -- The phone's Firebase installation id.
  token TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  -- The sign-in it came with, so that signing out, out everywhere and running out take it along.
  session TEXT NOT NULL REFERENCES sessions (token_hash) ON DELETE CASCADE,
  -- The kinds it wants, comma-separated.
  kinds TEXT NOT NULL,
  -- Day since 1970 the app last said it. It goes after 60 days.
  seen_day INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
CREATE INDEX push_tokens_account ON push_tokens (account_id);
CREATE INDEX push_tokens_session ON push_tokens (session);
CREATE INDEX push_tokens_seen ON push_tokens (seen_day);

-- So that nobody is sent more than a day's messages.
ALTER TABLE accounts ADD COLUMN push_day INTEGER NOT NULL DEFAULT 0;
ALTER TABLE accounts ADD COLUMN push_today INTEGER NOT NULL DEFAULT 0;
-- When a client was last told of their trainer's changes.
ALTER TABLE coaching ADD COLUMN told_ms INTEGER NOT NULL DEFAULT 0;
