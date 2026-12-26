-- Blood Bank – PostgreSQL schema (safe to run more than once)

CREATE TABLE IF NOT EXISTS users (
  id            BIGSERIAL PRIMARY KEY,
  full_name     TEXT NOT NULL,
  phone         TEXT NOT NULL UNIQUE,
  password_hash TEXT,
  google_sub    TEXT UNIQUE,
  email         TEXT,
  address       TEXT,
  role          TEXT NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS donors (
  id                BIGSERIAL PRIMARY KEY,
  user_id           BIGINT UNIQUE REFERENCES users(id) ON DELETE SET NULL,
  full_name         TEXT NOT NULL,
  phone             TEXT NOT NULL UNIQUE,
  email             TEXT,
  blood_group       TEXT NOT NULL CHECK (blood_group IN ('A+','A-','B+','B-','AB+','AB-','O+','O-')),
  gender            TEXT NOT NULL CHECK (gender IN ('Male','Female','Other')),
  dob               DATE NOT NULL,
  weight_kg         NUMERIC(5,1) NOT NULL CHECK (weight_kg > 20 AND weight_kg < 250),
  district          TEXT NOT NULL,
  address           TEXT,
  last_donation     DATE,
  medical_notes     TEXT,
  emergency_contact TEXT,
  available         BOOLEAN NOT NULL DEFAULT TRUE,
  consent           BOOLEAN NOT NULL DEFAULT TRUE,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS donors_group_idx ON donors (blood_group);
CREATE INDEX IF NOT EXISTS donors_district_idx ON donors (lower(district));

CREATE TABLE IF NOT EXISTS requests (
  id            BIGSERIAL PRIMARY KEY,
  user_id       BIGINT REFERENCES users(id) ON DELETE SET NULL,
  patient_name  TEXT NOT NULL,
  blood_group   TEXT NOT NULL CHECK (blood_group IN ('A+','A-','B+','B-','AB+','AB-','O+','O-')),
  units         INT  NOT NULL CHECK (units BETWEEN 1 AND 20),
  component     TEXT NOT NULL DEFAULT 'Whole blood',
  hospital      TEXT NOT NULL,
  district      TEXT NOT NULL,
  contact_name  TEXT NOT NULL,
  contact_phone TEXT NOT NULL,
  urgency       TEXT NOT NULL DEFAULT 'Normal' CHECK (urgency IN ('Normal','Urgent','Critical')),
  needed_by     DATE,
  reason        TEXT,
  status        TEXT NOT NULL DEFAULT 'Open' CHECK (status IN ('Open','Partially fulfilled','Fulfilled','Cancelled')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS requests_status_idx ON requests (status);

-- A donor saying "I can donate" for a request
CREATE TABLE IF NOT EXISTS request_responses (
  id          BIGSERIAL PRIMARY KEY,
  request_id  BIGINT NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
  donor_id    BIGINT NOT NULL REFERENCES donors(id) ON DELETE CASCADE,
  message     TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (request_id, donor_id)
);

CREATE TABLE IF NOT EXISTS donations (
  id          BIGSERIAL PRIMARY KEY,
  donor_id    BIGINT NOT NULL REFERENCES donors(id) ON DELETE CASCADE,
  request_id  BIGINT REFERENCES requests(id) ON DELETE SET NULL,
  donated_on  DATE NOT NULL,
  units       INT NOT NULL DEFAULT 1,
  location    TEXT,
  hemoglobin  NUMERIC(4,1),
  recorded_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Units held by the bank, one row per lot
CREATE TABLE IF NOT EXISTS stock_lots (
  id           BIGSERIAL PRIMARY KEY,
  blood_group  TEXT NOT NULL CHECK (blood_group IN ('A+','A-','B+','B-','AB+','AB-','O+','O-')),
  units        INT  NOT NULL CHECK (units >= 0),
  collected_on DATE NOT NULL,
  expires_on   DATE NOT NULL,
  source       TEXT,
  donation_id  BIGINT REFERENCES donations(id) ON DELETE SET NULL,
  discarded    BOOLEAN NOT NULL DEFAULT FALSE
);

-- Units given out from stock to a request
CREATE TABLE IF NOT EXISTS stock_issues (
  id          BIGSERIAL PRIMARY KEY,
  request_id  BIGINT NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
  lot_id      BIGINT REFERENCES stock_lots(id) ON DELETE SET NULL,
  blood_group TEXT NOT NULL,
  units       INT NOT NULL,
  issued_by   BIGINT REFERENCES users(id) ON DELETE SET NULL,
  issued_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- "Ask to donate": a user asks one donor. Phone numbers are shared only after the donor accepts.
CREATE TABLE IF NOT EXISTS donor_asks (
  id           BIGSERIAL PRIMARY KEY,
  requester_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  donor_id     BIGINT NOT NULL REFERENCES donors(id) ON DELETE CASCADE,
  request_id   BIGINT REFERENCES requests(id) ON DELETE SET NULL,
  message      TEXT,
  status       TEXT NOT NULL DEFAULT 'Pending' CHECK (status IN ('Pending','Accepted','Declined','Cancelled')),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  responded_at TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS donor_asks_one_pending ON donor_asks (requester_id, donor_id) WHERE status = 'Pending';
CREATE INDEX IF NOT EXISTS donor_asks_donor_idx ON donor_asks (donor_id, status);

-- Phones that get push notifications (Firebase Cloud Messaging token per installed app)
CREATE TABLE IF NOT EXISTS push_tokens (
  token      TEXT PRIMARY KEY,
  user_id    BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS push_tokens_user_idx ON push_tokens (user_id);

-- v1.5: Google sign-in (for databases created before it)
ALTER TABLE users ADD COLUMN IF NOT EXISTS google_sub TEXT UNIQUE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS address TEXT;
ALTER TABLE users ALTER COLUMN password_hash DROP NOT NULL;

-- v1.7: patient / donor mode, automatic alerts, donations confirmed by both sides
ALTER TABLE users ADD COLUMN IF NOT EXISTS mode TEXT CHECK (mode IN ('patient','donor','both'));
ALTER TABLE requests ADD COLUMN IF NOT EXISTS alerted INT NOT NULL DEFAULT 0;
ALTER TABLE request_responses ADD COLUMN IF NOT EXISTS family_said TEXT CHECK (family_said IN ('yes','no'));
ALTER TABLE request_responses ADD COLUMN IF NOT EXISTS donor_said TEXT CHECK (donor_said IN ('yes','no'));
ALTER TABLE request_responses ADD COLUMN IF NOT EXISTS donation_id BIGINT REFERENCES donations(id) ON DELETE SET NULL;
ALTER TABLE donations ADD COLUMN IF NOT EXISTS verified TEXT NOT NULL DEFAULT 'staff';
CREATE INDEX IF NOT EXISTS donations_donor_idx ON donations (donor_id);
