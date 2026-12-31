-- Planned workouts ("meets" in code): a team workout with a day. Nothing of the sets done is here:
-- that is the team workout's, which starting one makes.

CREATE TABLE meets (
  -- Made by the phone, so that making one twice makes one.
  id TEXT PRIMARY KEY,
  host_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  -- Whoever holds it may answer.
  code TEXT NOT NULL UNIQUE,
  -- The plan file, with its one workout; '' once cancelled.
  plan TEXT NOT NULL CHECK (length(CAST(plan AS BLOB)) <= 16384),
  -- Up to 8 [moment, minutes from UTC on the host's phone then], oldest first.
  starts TEXT NOT NULL,
  -- The newest moment it ever had. It goes the day after.
  last_start INTEGER NOT NULL,
  -- Every week: the host's phone adds the next dates.
  every INTEGER NOT NULL,
  -- Grows when a day or time changes, and everyone is asked again.
  version INTEGER NOT NULL DEFAULT 1,
  -- Grows when the workout changes. Answers stay.
  plan_version INTEGER NOT NULL DEFAULT 1,
  -- Kept until its last date, so that a change still waiting on a phone cannot bring it back.
  cancelled_at INTEGER
) STRICT, WITHOUT ROWID;
CREATE INDEX meets_host ON meets (host_id);
CREATE INDEX meets_last ON meets (last_start);
-- 20 open ones for each host.
CREATE TRIGGER meets_limit BEFORE INSERT ON meets
WHEN (SELECT count(*) FROM meets WHERE host_id = new.host_id AND cancelled_at IS NULL
      AND last_start > unixepoch() * 1000 - 21600000) >= 20
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;

-- Who is asked, or came by the code. The host is not among them.
CREATE TABLE meet_people (
  meet_id TEXT NOT NULL REFERENCES meets (id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  answer TEXT NOT NULL DEFAULT 'new' CHECK (answer IN ('new', 'seen', 'yes', 'no')),
  -- The version that was answered; 0 before an answer.
  answered INTEGER NOT NULL DEFAULT 0,
  -- The moments of a weekly one that they said no to.
  skipped TEXT NOT NULL DEFAULT '[]',
  PRIMARY KEY (meet_id, account_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX meet_people_account ON meet_people (account_id);
-- 8 people, the host included.
CREATE TRIGGER meet_people_limit BEFORE INSERT ON meet_people
WHEN (SELECT count(*) FROM meet_people WHERE meet_id = new.meet_id) >= 7
  AND NOT EXISTS (SELECT 1 FROM meet_people WHERE meet_id = new.meet_id AND account_id = new.account_id)
BEGIN
  SELECT RAISE(ABORT, 'limit reached');
END;

-- The team workout that was started for a date, so that two who tap at once end in one. Its team may
-- be over: then the row counts for nothing.
CREATE TABLE meet_starts (
  meet_id TEXT NOT NULL REFERENCES meets (id) ON DELETE CASCADE,
  start INTEGER NOT NULL,
  team_id TEXT NOT NULL,
  PRIMARY KEY (meet_id, start)
) STRICT, WITHOUT ROWID;
