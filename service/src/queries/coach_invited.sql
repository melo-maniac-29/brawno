SELECT i.code, i.expires_at, a.id, a.handle, a.name, a.avatar
FROM coach_invites i JOIN accounts a ON a.id = i.trainer_id
WHERE i.client_id = ?1 AND i.expires_at > ?2
