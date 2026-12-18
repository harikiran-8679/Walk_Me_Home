CREATE TABLE IF NOT EXISTS sessions (
    id uuid PRIMARY KEY,
    token_hash bytea NOT NULL UNIQUE,
    status text NOT NULL DEFAULT 'pending' CHECK (status IN
        ('pending','watching','confirming','battery_died','tier1','tier2','tier3','ended')),
    created_at timestamptz NOT NULL DEFAULT now(),
    ended_at timestamptz,
    last_heartbeat timestamptz,
    battery smallint CHECK (battery BETWEEN 0 AND 100),
    battery_low boolean NOT NULL DEFAULT false,
    lat double precision CHECK (lat BETWEEN -90 AND 90),
    lng double precision CHECK (lng BETWEEN -180 AND 180),
    received integer NOT NULL DEFAULT 0,
    deadline timestamptz,
    escalated_at timestamptz,
    incident integer NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS active_sessions ON sessions(last_heartbeat)
    WHERE ended_at IS NULL;
CREATE TABLE IF NOT EXISTS phone_events (
    session_id uuid REFERENCES sessions ON DELETE CASCADE,
    event_id uuid NOT NULL,
    PRIMARY KEY(session_id,event_id)
);
CREATE TABLE IF NOT EXISTS timeline (
    session_id uuid REFERENCES sessions ON DELETE CASCADE,
    incident integer NOT NULL,
    kind text NOT NULL,
    at timestamptz NOT NULL DEFAULT now(),
    audience text NOT NULL,
    PRIMARY KEY(session_id,incident,kind)
);
CREATE TABLE IF NOT EXISTS band_events (
    band_id text NOT NULL,
    event_id uuid NOT NULL,
    payload jsonb NOT NULL,
    received_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(band_id,event_id)
);
CREATE TABLE IF NOT EXISTS worker_health (
    singleton boolean PRIMARY KEY CHECK(singleton),
    tick timestamptz NOT NULL
);

CREATE TABLE IF NOT EXISTS invites (
    digest bytea PRIMARY KEY,
    session_id uuid NOT NULL REFERENCES sessions ON DELETE CASCADE,
    share_location boolean NOT NULL,
    chat_id bigint
);
CREATE TABLE IF NOT EXISTS deliveries (
    session_id uuid NOT NULL REFERENCES sessions ON DELETE CASCADE,
    incident integer NOT NULL,
    kind text NOT NULL,
    chat_id bigint NOT NULL,
    sent_at timestamptz,
    next_attempt timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(session_id, incident, kind, chat_id)
);

ALTER TABLE sessions ADD COLUMN IF NOT EXISTS parent_id uuid REFERENCES sessions ON DELETE CASCADE;
ALTER TABLE sessions ADD COLUMN IF NOT EXISTS band_id text;
ALTER TABLE sessions ADD COLUMN IF NOT EXISTS signal integer;
CREATE UNIQUE INDEX IF NOT EXISTS one_active_pair ON sessions(band_id) WHERE ended_at IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS one_band_per_journey ON sessions(parent_id) WHERE ended_at IS NULL;

-- Additive upgrade for existing Compose volumes. Old fixes have unknown age.
ALTER TABLE sessions ADD COLUMN IF NOT EXISTS fix_at timestamptz;
ALTER TABLE sessions ADD COLUMN IF NOT EXISTS simulated boolean;
ALTER TABLE deliveries ADD COLUMN IF NOT EXISTS failed_at timestamptz;
ALTER TABLE invites ADD COLUMN IF NOT EXISTS monitor_hash bytea;
CREATE UNIQUE INDEX IF NOT EXISTS monitor_links ON invites(monitor_hash) WHERE monitor_hash IS NOT NULL;
