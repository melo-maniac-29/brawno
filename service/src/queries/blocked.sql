SELECT other_id AS id, handle, name, avatar, n
FROM blocks
WHERE account_id = ?1 AND n < ?2
ORDER BY n DESC
LIMIT 21
