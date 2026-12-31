-- A part left out (its _for null; ?11 for may_name) stays. A part sent replaces the stored one if
-- ?12 = 1 and ?2 is above the stored n, and else can only take away; then n goes above both, so that
-- what another phone sends without having seen this is refused too. In one statement, so that two
-- requests at once cannot undo each other.
INSERT INTO shown (account_id, n, year_for, year, year_to, lift_for, lift, week_for, week, week_of, may_name)
VALUES (?1, ?2, coalesce(?3, 0), ?4, ?5, coalesce(?6, 0), ?7, coalesce(?8, 0), ?9, ?10, coalesce(?11, 0))
ON CONFLICT (account_id) DO UPDATE SET
  year_for = CASE WHEN ?3 IS NULL THEN year_for WHEN ?12 AND excluded.n > n THEN excluded.year_for ELSE min(year_for, excluded.year_for) END,
  year = CASE WHEN ?3 IS NULL THEN year WHEN ?12 AND excluded.n > n THEN excluded.year WHEN excluded.year_for > 0 THEN year END,
  year_to = CASE WHEN ?3 IS NULL THEN year_to WHEN ?12 AND excluded.n > n THEN excluded.year_to WHEN excluded.year_for > 0 THEN year_to END,
  lift_for = CASE WHEN ?6 IS NULL THEN lift_for WHEN ?12 AND excluded.n > n THEN excluded.lift_for ELSE min(lift_for, excluded.lift_for) END,
  lift = CASE WHEN ?6 IS NULL THEN lift WHEN ?12 AND excluded.n > n THEN excluded.lift WHEN excluded.lift_for > 0 THEN lift END,
  week_for = CASE WHEN ?8 IS NULL THEN week_for WHEN ?12 AND excluded.n > n THEN excluded.week_for ELSE min(week_for, excluded.week_for) END,
  week = CASE WHEN ?8 IS NULL THEN week WHEN ?12 AND excluded.n > n THEN excluded.week WHEN excluded.week_for > 0 THEN week END,
  week_of = CASE WHEN ?8 IS NULL THEN week_of WHEN ?12 AND excluded.n > n THEN excluded.week_of WHEN excluded.week_for > 0 THEN week_of END,
  may_name = CASE WHEN ?11 IS NULL THEN may_name WHEN ?12 AND excluded.n > n THEN excluded.may_name ELSE min(may_name, excluded.may_name) END,
  n = CASE WHEN ?12 AND excluded.n > n THEN excluded.n ELSE max(n, excluded.n) + 1 END
RETURNING n, year, year_to, year_for, lift, lift_for, week, week_of, week_for, may_name
