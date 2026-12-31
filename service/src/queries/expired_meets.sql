-- Run daily. ?1: now. A planned workout goes the day after its last date, with who was asked. One whose
-- host has an open report stays for the person who looks, 30 days at most.
DELETE FROM meets WHERE last_start <= ?1 - 86400000
  AND NOT (plan <> '' AND coalesce(cancelled_at, last_start) > ?1 - 2592000000
    AND EXISTS (SELECT 1 FROM reports r WHERE r.account_id = meets.host_id AND r.closed = 0))
