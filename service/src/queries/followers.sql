SELECT a.id, a.handle, a.name, a.avatar, f.n
FROM follows f
CROSS JOIN accounts a ON a.id = f.account_id
WHERE f.other_id = ?1 AND f.shown = 1 AND f.n < ?2
ORDER BY f.n DESC
LIMIT 21
