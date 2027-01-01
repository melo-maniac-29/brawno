-- How many use the app (README.md, Counting): the week each account last came, and two numbers for
-- each week. A week is its Monday, in days since 1970 (UTC). No time, and in `weekly` nobody.
ALTER TABLE accounts ADD COLUMN seen_week INTEGER;

CREATE TABLE weekly (
  week INTEGER PRIMARY KEY,
  made INTEGER NOT NULL DEFAULT 0,
  opened INTEGER NOT NULL DEFAULT 0
) STRICT;

-- Counted as it happens, so that the numbers stay when an account goes. Accounts from before this
-- have no week, and count as opened from the next time they come.
CREATE TRIGGER accounts_made AFTER INSERT ON accounts WHEN new.seen_week IS NOT NULL BEGIN
  INSERT INTO weekly (week, made, opened) VALUES (new.seen_week, 1, 1)
  ON CONFLICT (week) DO UPDATE SET made = made + 1, opened = opened + 1;
END;
CREATE TRIGGER accounts_opened AFTER UPDATE OF seen_week ON accounts WHEN new.seen_week IS NOT old.seen_week BEGIN
  INSERT INTO weekly (week, opened) VALUES (new.seen_week, 1)
  ON CONFLICT (week) DO UPDATE SET opened = opened + 1;
END;
