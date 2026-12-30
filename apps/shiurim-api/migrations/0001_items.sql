-- What people saved in the apps: goals, favorites, what they finished, where they stopped.
-- `value` is the app's own JSON, which this API doesn't read; null once deleted, and kept so that the other devices hear.
-- `at`: when the person did it, by their device's clock (ms), never later than now. The latest wins.
-- `rev`: its place in the order in which this account's changes for this app arrived; devices ask for what came after one.
CREATE TABLE item (
  user_id TEXT NOT NULL,
  app     TEXT NOT NULL,
  kind    TEXT NOT NULL,
  key     TEXT NOT NULL,
  value   TEXT,
  at      INTEGER NOT NULL,
  rev     INTEGER NOT NULL,
  PRIMARY KEY (user_id, app, kind, key)
) WITHOUT ROWID;
CREATE INDEX item_rev ON item (user_id, app, rev);

CREATE TABLE latest (
  user_id TEXT NOT NULL,
  app     TEXT NOT NULL,
  rev     INTEGER NOT NULL,
  PRIMARY KEY (user_id, app)
) WITHOUT ROWID;

-- One row: until when the deleted accounts were asked for.
CREATE TABLE purged (id INTEGER PRIMARY KEY CHECK (id = 1), until INTEGER NOT NULL);
INSERT INTO purged (id, until) VALUES (1, 0);
