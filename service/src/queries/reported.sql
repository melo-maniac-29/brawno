-- For the maintainer (`./review`): reports about profiles and about plans that are still listed.
SELECT r.account_id, r.plan_id, r.reason, r.note, a.name, a.handle, a.line, a.town, a.links, a.version AS account_version, p.title, p.version
FROM reports r
LEFT JOIN accounts a ON a.id = r.account_id
LEFT JOIN plans p ON p.id = r.plan_id
WHERE r.closed = 0
ORDER BY r.n
LIMIT 50
