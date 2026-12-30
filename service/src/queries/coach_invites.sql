SELECT code, expires_at, client_id FROM coach_invites WHERE trainer_id = ?1 AND expires_at > ?2
