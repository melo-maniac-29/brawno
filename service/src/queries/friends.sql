SELECT a.id, a.handle, a.name, f.n
FROM follows f
CROSS JOIN follows g ON g.account_id = f.other_id AND g.other_id = f.account_id AND g.shown = 1
CROSS JOIN accounts a ON a.id = f.other_id
WHERE f.account_id = ?1 AND f.n < ?2 AND f.shown = 1
ORDER BY f.n DESC
LIMIT 21
