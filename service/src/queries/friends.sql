SELECT a.id, a.handle, a.name, a.avatar, coalesce(s.may_name, 0) AS may_name, f.n
FROM follows f
CROSS JOIN follows g ON g.account_id = f.other_id AND g.other_id = f.account_id AND g.shown = 1
CROSS JOIN accounts a ON a.id = f.other_id
LEFT JOIN shown s ON s.account_id = f.other_id
WHERE f.account_id = ?1 AND f.n < ?2 AND f.shown = 1
ORDER BY f.n DESC
LIMIT 21
