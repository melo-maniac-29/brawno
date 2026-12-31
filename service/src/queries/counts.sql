-- How many the account (?1) follows and blocks, and how many follow it: counted to 1,001 at most, so
-- that the price of asking has an end.
SELECT a.following, a.blocking AS blocked,
  (SELECT count(*) FROM (SELECT 1 FROM follows WHERE other_id = a.id AND shown = 1 LIMIT 1001)) AS followers
FROM accounts a
WHERE a.id = ?1
