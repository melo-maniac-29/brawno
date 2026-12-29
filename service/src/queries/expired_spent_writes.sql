-- Run daily. ?1: now. The CAST matters: D1 binds a float, and dividing one would take today's too.
DELETE FROM spent_writes WHERE day < CAST(?1 AS INTEGER) / 86400000
