SELECT a.id, a.handle, a.name, f.n
FROM follows f
CROSS JOIN accounts a ON a.id = f.account_id
WHERE f.other_id = ?1 AND f.n < ?2 AND a.adult_month <= ?3
ORDER BY f.n DESC
LIMIT 21
