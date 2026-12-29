-- Run daily. ?1: now.
DELETE FROM used_nonces WHERE expires_at <= ?1
