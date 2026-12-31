-- Invitations still open: the session runs, its host still and the invited follow each other, both ways
-- as the other can see, and the host did not remove them.
SELECT t.id AS team, t.ends_at, a.id, a.handle, a.name, a.avatar
FROM team_invites i
JOIN teams t ON t.id = i.team_id
JOIN accounts a ON a.id = t.host_id
JOIN follows f ON f.account_id = t.host_id AND f.other_id = i.account_id AND f.shown = 1
JOIN follows g ON g.account_id = i.account_id AND g.other_id = t.host_id AND g.shown = 1
WHERE i.account_id = ?1 AND t.ends_at > ?2
AND NOT EXISTS (SELECT 1 FROM team_removed r JOIN sign_ins s ON s.key = r.key
  WHERE r.team_id = t.id AND s.account_id = ?1)
LIMIT 20
