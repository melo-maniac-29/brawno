-- Run daily. ?1: now. Deletes what is out of date, as `profile.sql` hides it; who sees each part stays.
-- Every row is looked at, once a day: no index.
UPDATE shown SET
  year = CASE WHEN year_to > date(?1 / 1000, 'unixepoch', '-364 days') THEN year END,
  year_to = CASE WHEN year_to > date(?1 / 1000, 'unixepoch', '-364 days') THEN year_to END,
  week = CASE WHEN week_of > date(?1 / 1000, 'unixepoch', '-8 days') THEN week END,
  week_of = CASE WHEN week_of > date(?1 / 1000, 'unixepoch', '-8 days') THEN week_of END,
  lift = CASE WHEN date(json_extract(lift, '$.from') || '-01', (json_array_length(lift, '$.weights') - 1) || ' months')
    > date(?1 / 1000, 'unixepoch', 'start of month', '-12 months') THEN lift END
WHERE year_to <= date(?1 / 1000, 'unixepoch', '-364 days')
  OR week_of <= date(?1 / 1000, 'unixepoch', '-8 days')
  OR date(json_extract(lift, '$.from') || '-01', (json_array_length(lift, '$.weights') - 1) || ' months')
    <= date(?1 / 1000, 'unixepoch', 'start of month', '-12 months')
