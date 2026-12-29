-- Run daily. ?1: now.
DELETE FROM barred WHERE until <= ?1
