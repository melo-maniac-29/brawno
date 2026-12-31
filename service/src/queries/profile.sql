-- A profile by its handle (?1), with all that decides what the asker (?2, '' signed out) sees of it.
-- ?3 is now, in seconds. What is out of date is not read out.
SELECT a.id, a.adult_month, a.handle, a.name, a.line, a.town, a.links, a.avatar,
  EXISTS (SELECT 1 FROM blocks WHERE account_id = ?2 AND other_id = a.id)
    OR EXISTS (SELECT 1 FROM blocks WHERE account_id = a.id AND other_id = ?2) AS blocked,
  -- Null when not followed; 0 for a follow made under 18.
  (SELECT shown FROM follows WHERE account_id = ?2 AND other_id = a.id) AS i_follow,
  EXISTS (SELECT 1 FROM follows WHERE account_id = a.id AND other_id = ?2 AND shown = 1) AS follows_me,
  s.year_for, s.year_to,
  CASE WHEN s.year_to > date(?3, 'unixepoch', '-364 days') THEN s.year END AS year,
  s.lift_for,
  CASE WHEN date(json_extract(s.lift, '$.from') || '-01', (json_array_length(s.lift, '$.weights') - 1) || ' months')
    > date(?3, 'unixepoch', 'start of month', '-12 months') THEN s.lift END AS lift,
  s.week_for, s.week_of,
  CASE WHEN s.week_of > date(?3, 'unixepoch', '-8 days') THEN s.week END AS week
FROM accounts a
LEFT JOIN shown s ON s.account_id = a.id
WHERE a.handle = ?1
