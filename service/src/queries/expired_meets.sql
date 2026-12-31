-- Run daily. ?1: now. A planned workout goes the day after its last date, with who was asked.
DELETE FROM meets WHERE last_start <= ?1 - 86400000
