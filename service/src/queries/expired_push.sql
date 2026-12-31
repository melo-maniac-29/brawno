DELETE FROM push_tokens WHERE seen_day < ?1 / 86400000 - 60
