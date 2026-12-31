-- One's own stored state, and the name without which there is none. Nulls before the first.
SELECT a.name, s.n, s.year, s.year_to, s.year_for, s.lift, s.lift_for, s.week, s.week_of, s.week_for, s.may_name
FROM accounts a
LEFT JOIN shown s ON s.account_id = a.id
WHERE a.id = ?1
