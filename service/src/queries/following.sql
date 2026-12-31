SELECT a.id, a.handle, a.name, a.avatar, f.n
FROM follows f
CROSS JOIN accounts a ON a.id = f.other_id
WHERE f.account_id = ?1 AND f.n < ?2
ORDER BY f.n DESC
LIMIT 21
