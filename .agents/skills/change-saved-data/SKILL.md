---
name: change-saved-data
description: Use before changing what Brawno stores - a table or column in rust/core/src/db.rs, the JSON kept in a column, the backup file, or a file in service/migrations. A mistake here loses people's training and cannot be taken back.
---

# Changing saved data

First ask whether it must be saved at all. What can be worked out from saved sets should be.

## In the app

1. **Add an entry at the end of `MIGRATIONS`** in `rust/core/src/db.rs`. Never edit, reorder or remove one: phones
   count how many they have run, so an edited entry never runs again.
2. **JSON in a column has no migration.** Old rows must still be read: a new field needs a serde default, and a
   renamed one still accepts its old name.
3. **Test the upgrade with data in it.** Copy the newest `a_version_…_file_with_data` test in `db.rs`: migrate to the
   version before yours, insert rows as that version wrote them, open the store, and check the old rows and the new
   feature.
4. **Decide about the backup.** What a person entered belongs in it; what this phone is only waiting to send does not.
   For a new field, change `rust/core/src/backup.rs`, `docs/backup-format.md` and `rust/core/tests/backup.rs`
   together. If an older app would lose or misread it, raise `FORMAT`; if it can skip it, do not.
5. **Restore a backup without the new field** in a test. People have old files.

## In the service

1. **Add the next number** in `service/migrations`. Then, in that folder:
   `shasum -a 256 *.sql > ../migrations.sha256`. The lines that were there must not change.
2. **The old version keeps running while the migration is applied**, so it must work with the new tables: add, do not
   rename or drop.
3. **`service/test/migrate.test.mjs` applies it to a database with rows.** Add what your change could harm.
4. **The `migrations` list in `wrangler.jsonc` is another thing**, for Durable Objects. Add at its end only, and never
   renumber: once deployed there is no way back to before it.

## Before you call it done

Run `./check`, and `service/check` for the service. In the commit, say what happens to data that already exists.
