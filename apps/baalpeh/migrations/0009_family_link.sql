-- Family app parent email link (docs/family-app/04-parent-auth.md). Additive. No PIN data is stored.
CREATE TABLE family_devices (
  id            TEXT PRIMARY KEY,              -- public id (randomUUID), shown in emails as a short ref
  install_id    TEXT NOT NULL UNIQUE,          -- random per installation, from the app; a re-link replaces the row
  email         TEXT NOT NULL,                 -- normalized like users.email
  token_hash    TEXT NOT NULL UNIQUE,          -- sha256 of the bearer token; the token is never stored
  label         TEXT NOT NULL,                 -- parent-chosen or model name, max 40 chars
  platform      TEXT NOT NULL CHECK (platform IN ('ios', 'android')),
  created_at    INTEGER NOT NULL,
  last_seen_at  INTEGER NOT NULL
);
CREATE INDEX family_devices_email ON family_devices (email);

-- Emailed 6-digit codes for linking and for PIN recovery. The code is never stored.
CREATE TABLE family_codes (
  id           TEXT PRIMARY KEY,
  purpose      TEXT NOT NULL CHECK (purpose IN ('link', 'recover')),
  email        TEXT NOT NULL,
  install_id   TEXT NOT NULL,                  -- the code only works from the installation that asked
  device_id    TEXT,                           -- recover: family_devices.id
  code_hash    TEXT NOT NULL,                  -- HMAC(AUTH_SECRET, "fam:"+id+":"+code)
  created_at   INTEGER NOT NULL,
  expires_at   INTEGER NOT NULL,               -- created_at + 15 min
  attempts     INTEGER NOT NULL DEFAULT 0,
  consumed_at  INTEGER,                        -- used, superseded, too many tries, or send failed
  -- link: the label and platform sent to /link/start, stored on the device row by /link/confirm (its body has neither)
  label        TEXT,
  platform     TEXT CHECK (platform IS NULL OR platform IN ('ios', 'android'))
);
CREATE INDEX family_codes_install_purpose ON family_codes (install_id, purpose, created_at);
CREATE INDEX family_codes_expires ON family_codes (expires_at);
