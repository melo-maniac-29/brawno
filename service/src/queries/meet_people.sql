-- Who is asked to these planned workouts (?1: a JSON list of ids), without those blocked with the one
-- asking (?2).
SELECT p.meet_id, p.account_id AS id, a.handle, a.name, a.avatar, p.answer, p.skipped
FROM meet_people p
CROSS JOIN accounts a ON a.id = p.account_id
WHERE p.meet_id IN (SELECT value FROM json_each(?1))
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = ?2 AND b.other_id = p.account_id)
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = p.account_id AND b.other_id = ?2)
