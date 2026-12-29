SELECT p.id, p.title, p.about, p.place, p.days, p.uses, p.version, p.updated_at, p.status, p.owner_id, a.handle, a.name AS author, p.n, p.card
FROM plans p
CROSS JOIN accounts a ON a.id = p.owner_id
WHERE p.owner_id = ?1 AND p.n < ?2 AND p.status = 'listed'
ORDER BY p.n DESC
LIMIT 21
