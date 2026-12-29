-- For the maintainer (`./review`): plans waiting for a person, or hidden by reports, oldest first.
SELECT p.id, p.version, p.status, p.title, a.id AS author_id, a.name AS author,
  (SELECT count(*) FROM reports r WHERE r.plan_id = p.id AND r.closed = 0) AS reports
FROM plans p
CROSS JOIN accounts a ON a.id = p.owner_id
WHERE p.status IN ('waiting', 'hidden')
ORDER BY p.n
LIMIT 50
