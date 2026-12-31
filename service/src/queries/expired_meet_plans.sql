-- Run daily. ?1: now. A cancelled one kept its workout only for an open report about its host.
UPDATE meets SET plan = '' WHERE cancelled_at IS NOT NULL AND plan <> ''
  AND (cancelled_at <= ?1 - 2592000000
    OR NOT EXISTS (SELECT 1 FROM reports r WHERE r.account_id = meets.host_id AND r.closed = 0))
