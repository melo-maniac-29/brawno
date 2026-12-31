-- Replaces the whole (?12 = 1, and ?2 above the stored n), or else only takes away. In one
-- statement, so that two requests at once cannot undo each other.
INSERT INTO shown (account_id, n, year_for, year, year_to, lift_for, lift, week_for, week, week_of, may_name)
VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
ON CONFLICT (account_id) DO UPDATE SET
  year_for = CASE WHEN ?12 AND excluded.n > n THEN excluded.year_for ELSE min(year_for, excluded.year_for) END,
  year = CASE WHEN ?12 AND excluded.n > n THEN excluded.year WHEN excluded.year_for > 0 THEN year END,
  year_to = CASE WHEN ?12 AND excluded.n > n THEN excluded.year_to WHEN excluded.year_for > 0 THEN year_to END,
  lift_for = CASE WHEN ?12 AND excluded.n > n THEN excluded.lift_for ELSE min(lift_for, excluded.lift_for) END,
  lift = CASE WHEN ?12 AND excluded.n > n THEN excluded.lift WHEN excluded.lift_for > 0 THEN lift END,
  week_for = CASE WHEN ?12 AND excluded.n > n THEN excluded.week_for ELSE min(week_for, excluded.week_for) END,
  week = CASE WHEN ?12 AND excluded.n > n THEN excluded.week WHEN excluded.week_for > 0 THEN week END,
  week_of = CASE WHEN ?12 AND excluded.n > n THEN excluded.week_of WHEN excluded.week_for > 0 THEN week_of END,
  may_name = CASE WHEN ?12 AND excluded.n > n THEN excluded.may_name ELSE min(may_name, excluded.may_name) END,
  n = CASE WHEN ?12 THEN max(n, excluded.n) ELSE n END
RETURNING n, year, year_to, year_for, lift, lift_for, week, week_of, week_for, may_name
