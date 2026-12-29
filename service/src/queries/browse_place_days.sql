-- The most trained with first. ?1, ?2: where the page starts; ?3: who is asking, or null.
SELECT p.id, p.title, p.about, p.place, p.days, p.uses, p.version, p.updated_at, p.status, p.owner_id, a.handle, a.name AS author, p.n, p.card
FROM plans p
CROSS JOIN accounts a ON a.id = p.owner_id
WHERE p.status = 'listed' AND (p.uses, p.n) < (?1, ?2)
  AND p.place = ?4 AND p.days = ?5
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = ?3 AND b.other_id = p.owner_id)
  AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.account_id = p.owner_id AND b.other_id = ?3)
ORDER BY p.uses DESC, p.n DESC
LIMIT 21
