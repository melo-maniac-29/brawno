SELECT c.n, c.client_id, a.handle, a.name, a.avatar, c.from_ms, c.history, c.weight, c.notes,
  c.last_ms, c.week_of, c.planned, c.done, c.asks
FROM coaching c JOIN accounts a ON a.id = c.client_id
WHERE c.trainer_id = ?1 AND c.n > ?2
ORDER BY c.n LIMIT 21
