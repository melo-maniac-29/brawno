-- Run daily. ?1: now.
DELETE FROM writes WHERE at < ?1 - 30 * 86400000
