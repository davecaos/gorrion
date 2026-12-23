//// These tests need a Postgres they can write to. Set
//// GORRION_TEST_DATABASE_URL to run them; without it they are skipped.

import envoy
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/io
import gleam/list
import gleeunit/should
import gorrion
import gorrion/types
import pog
import simplifile

pub fn migrate_with_timeout_applies_a_migration_slower_than_5_seconds_test() {
  use db, dir <- with_db("migrations_slow")
  let assert Ok(_) =
    simplifile.write(dir <> "/001_slow.sql", slow_migration(seconds: "6"))

  gorrion.migrate_with_timeout(db: db, migrations_dir: dir, timeout: 30_000)
  |> should.equal(Ok(Nil))

  let assert Ok(status) = gorrion.status(db: db, migrations_dir: dir)
  list.map(status.applied, fn(m) { m.name }) |> should.equal(["slow"])
  table_exists(db) |> should.be_true
}

pub fn migrate_with_timeout_leaves_nothing_behind_when_time_runs_out_test() {
  use db, dir <- with_db("migrations_too_slow")
  let assert Ok(_) =
    simplifile.write(dir <> "/001_slow.sql", slow_migration(seconds: "2"))

  gorrion.migrate_with_timeout(db: db, migrations_dir: dir, timeout: 500)
  |> should.equal(
    Error(types.MigrationFailed(
      version: 1,
      name: "slow",
      reason: "QueryTimeout",
    )),
  )

  // Long enough for Postgres to finish the statement it was left running.
  process.sleep(2500)
  let assert Ok(status) = gorrion.status(db: db, migrations_dir: dir)
  status.applied |> should.equal([])
  table_exists(db) |> should.be_false
}

fn slow_migration(seconds seconds: String) -> String {
  "DO $$ BEGIN CREATE TABLE gorrion_timeout_test (id INT); PERFORM pg_sleep("
  <> seconds
  <> "); END $$"
}

fn table_exists(db: pog.Connection) -> Bool {
  let assert Ok(pog.Returned(_, [exists])) =
    pog.query("SELECT to_regclass('gorrion_timeout_test') IS NOT NULL")
    |> pog.returning(decode.at([0], decode.bool))
    |> pog.execute(db)
  exists
}

fn with_db(fixture: String, run: fn(pog.Connection, String) -> Nil) -> Nil {
  case envoy.get("GORRION_TEST_DATABASE_URL") {
    Error(Nil) -> io.println("Skipped: GORRION_TEST_DATABASE_URL is not set")
    Ok(url) -> {
      let assert Ok(config) = pog.url_config(process.new_name(fixture), url)
      let assert Ok(started) = pog.start(pog.pool_size(config, 1))
      let db = started.data
      let dir = "test/fixtures/" <> fixture
      let assert Ok(_) = simplifile.create_directory_all(dir)

      reset(db)
      run(db, dir)
      reset(db)
      let assert Ok(_) = simplifile.delete(dir)
      Nil
    }
  }
}

fn reset(db: pog.Connection) -> Nil {
  let assert Ok(_) =
    pog.query("DROP TABLE IF EXISTS gorrion_timeout_test, _schema_migrations")
    |> pog.execute(db)
  Nil
}
