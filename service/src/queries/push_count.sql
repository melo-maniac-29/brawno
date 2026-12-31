-- One message more for each of ?1 who has a phone that wants the kind ?3, is under the day's limit
-- and has no block with ?4, either way.
UPDATE accounts SET push_today = CASE WHEN push_day = ?2 THEN push_today + 1 ELSE 1 END, push_day = ?2
WHERE id IN (SELECT value FROM json_each(?1))
  AND (push_day <> ?2 OR push_today < 20)
  AND EXISTS (SELECT 1 FROM push_tokens t WHERE t.account_id = accounts.id AND instr(',' || t.kinds || ',', ?3))
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = accounts.id AND b.other_id = ?4)
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = ?4 AND b.other_id = accounts.id)
RETURNING id
