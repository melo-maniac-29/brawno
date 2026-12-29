-- Newest first, which the search index gives without sorting. ?1: what to look for; ?2: where the
-- page starts; ?3: who is asking, or null.
-- A page reads about as many rows as there are newer matches before it: cheap at the start of the
-- list, not deep in it. So searching has its own limit.
SELECT p.id, p.title, p.about, p.place, p.days, p.uses, p.version, p.updated_at, p.status, p.owner_id, a.handle, a.name AS author, p.n
FROM plan_search s
CROSS JOIN plans p ON p.n = s.rowid
CROSS JOIN accounts a ON a.id = p.owner_id
WHERE s.plan_search MATCH ?1 AND s.rowid < ?2 AND p.status = 'listed'
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = ?3 AND b.other_id = p.owner_id)
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = p.owner_id AND b.other_id = ?3)
ORDER BY s.rowid DESC
LIMIT 21
