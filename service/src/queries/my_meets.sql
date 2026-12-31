-- The planned workouts an account hosts or is asked to, that are not over. ?1: the account, ?2: the
-- moment before which a last date is over. Few for each account, and ordered by the Worker. Nobody is
-- asked to their own, so none comes twice.
SELECT m.id, m.host_id, a.handle, a.name, a.avatar, m.code, m.starts, m.last_start, m.every, m.version,
  m.plan_version, json_extract(m.plan, '$.title') AS title
FROM meets m
CROSS JOIN accounts a ON a.id = m.host_id
WHERE m.host_id = ?1 AND m.cancelled_at IS NULL AND m.last_start > ?2
UNION ALL
SELECT m.id, m.host_id, a.handle, a.name, a.avatar, m.code, m.starts, m.last_start, m.every, m.version,
  m.plan_version, json_extract(m.plan, '$.title')
FROM meet_people p
CROSS JOIN meets m ON m.id = p.meet_id
CROSS JOIN accounts a ON a.id = m.host_id
WHERE p.account_id = ?1 AND m.cancelled_at IS NULL AND m.last_start > ?2
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = ?1 AND b.other_id = m.host_id)
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = m.host_id AND b.other_id = ?1)
LIMIT 41
