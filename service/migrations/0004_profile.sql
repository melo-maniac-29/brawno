-- The profile: an avatar, and what a person chose to show. And what coaching's list was missing.
-- Never edit a released migration.

-- A few letters that say which parts an avatar is drawn from. Empty: none.
ALTER TABLE accounts ADD COLUMN avatar TEXT NOT NULL DEFAULT '' CHECK (length(avatar) <= 16);
-- As it could be seen when blocking, like the handle and name.
ALTER TABLE blocks ADD COLUMN avatar TEXT NOT NULL DEFAULT '';

-- What a profile shows, each part the latest whole the phone sent. `_for`: 0 nobody, 1 friends,
-- 2 anyone. What is for nobody is not kept.
CREATE TABLE shown (
  account_id TEXT PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  -- The phone's counter: one that is not above this can only take away.
  n INTEGER NOT NULL,
  -- 52 characters, one for each week, and the Monday of the last.
  year TEXT,
  year_to TEXT,
  year_for INTEGER NOT NULL CHECK (year_for IN (0, 1, 2)),
  -- One exercise over time, as JSON.
  lift TEXT,
  lift_for INTEGER NOT NULL CHECK (lift_for IN (0, 1, 2)),
  -- Seven days as JSON, and their Monday. Never for anyone: it says when someone is out.
  week TEXT,
  week_of TEXT,
  week_for INTEGER NOT NULL CHECK (week_for IN (0, 1)),
  may_name INTEGER NOT NULL CHECK (may_name IN (0, 1)),
  CHECK (year_for > 0 OR (year IS NULL AND year_to IS NULL)),
  CHECK (lift_for > 0 OR lift IS NULL),
  CHECK (week_for > 0 OR (week IS NULL AND week_of IS NULL))
) STRICT, WITHOUT ROWID;

-- What a client asks their trainer to have back, for the trainer's list: bit 7 for an ask, bits 0 to 6
-- for its days, Monday first. The default lets a Worker from before this column go on writing rows.
ALTER TABLE coaching ADD COLUMN asks INTEGER NOT NULL DEFAULT 0 CHECK (asks BETWEEN 0 AND 255);
