-- Run daily. ?1: now.
DELETE FROM held_handles WHERE until <= ?1
