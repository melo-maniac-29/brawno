-- For the maintainer (`./review`): reports about profiles and about plans that are still listed.
SELECT r.account_id, r.plan_id, r.reason, r.note, a.name, a.handle, a.line, a.town, a.links,
  (SELECT json_group_array(json_extract(value, '$.name')) FROM json_each(s.week) WHERE value IS NOT NULL) AS week_names,
  (SELECT json_group_array(json_array(json_extract(plan, '$.title'), json_extract(plan, '$.routines[0].name')))
    FROM meets WHERE host_id = r.account_id AND plan <> '') AS meet_names,
  a.version AS account_version, p.title, p.version
FROM reports r
LEFT JOIN accounts a ON a.id = r.account_id
LEFT JOIN shown s ON s.account_id = r.account_id
LEFT JOIN plans p ON p.id = r.plan_id
WHERE r.closed = 0
ORDER BY r.n
LIMIT 50
