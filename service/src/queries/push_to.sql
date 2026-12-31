SELECT token FROM push_tokens
WHERE account_id IN (SELECT value FROM json_each(?1)) AND instr(',' || kinds || ',', ?2)
