-- Run daily, a few at a time: each one's object is told to end first. ?1: now.
SELECT id FROM teams WHERE ends_at <= ?1 ORDER BY ends_at LIMIT 20
