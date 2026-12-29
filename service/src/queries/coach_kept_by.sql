SELECT k.n, a.id, a.handle, a.name FROM coach_kept k JOIN accounts a ON a.id = k.trainer_id WHERE k.client_id = ?1
