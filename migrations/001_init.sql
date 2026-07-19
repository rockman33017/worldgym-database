CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE TABLE data_sources (
    id smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code varchar(50) NOT NULL UNIQUE,
    display_name varchar(100) NOT NULL,
    base_url text NOT NULL,
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE cities (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_id smallint NOT NULL REFERENCES data_sources(id),
    source_key varchar(300) NOT NULL,
    display_name varchar(100) NOT NULL,
    normalized_name varchar(100) NOT NULL,
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (source_id, source_key)
);

CREATE TABLE clubs (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    city_id bigint NOT NULL REFERENCES cities(id),
    source_id smallint NOT NULL REFERENCES data_sources(id),
    source_key varchar(300) NOT NULL,
    slug varchar(250) NOT NULL,
    display_name varchar(150) NOT NULL,
    normalized_name varchar(150) NOT NULL,
    source_url text NOT NULL,
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (source_id, source_key),
    UNIQUE (source_id, slug)
);

CREATE TABLE categories (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_id smallint NOT NULL REFERENCES data_sources(id),
    source_key varchar(300) NOT NULL,
    display_name varchar(150) NOT NULL,
    normalized_name varchar(150) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (source_id, source_key)
);

CREATE TABLE courses (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_id smallint NOT NULL REFERENCES data_sources(id),
    source_key varchar(300) NOT NULL,
    display_name varchar(200) NOT NULL,
    normalized_name varchar(200) NOT NULL,
    category_id bigint REFERENCES categories(id),
    description text,
    source_url text,
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (source_id, source_key)
);

CREATE TABLE classrooms (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    club_id bigint NOT NULL REFERENCES clubs(id),
    source_id smallint NOT NULL REFERENCES data_sources(id),
    source_key varchar(300) NOT NULL,
    display_name varchar(150) NOT NULL,
    normalized_name varchar(150) NOT NULL,
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (source_id, source_key),
    UNIQUE (club_id, normalized_name)
);

CREATE TABLE instructors (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_id smallint NOT NULL REFERENCES data_sources(id),
    source_key varchar(300) NOT NULL,
    display_name varchar(150) NOT NULL,
    normalized_name varchar(150) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (source_id, source_key)
);

CREATE TABLE crawl_runs (
    id uuid PRIMARY KEY,
    trigger_type varchar(20) NOT NULL CHECK (trigger_type IN ('SCHEDULED', 'MANUAL', 'RETRY')),
    requested_start_date date NOT NULL,
    requested_end_date date,
    requested_city_id bigint REFERENCES cities(id),
    requested_club_id bigint REFERENCES clubs(id),
    discovered_end_date date,
    status varchar(20) NOT NULL CHECK (status IN ('PENDING', 'RUNNING', 'PARTIAL', 'SUCCEEDED', 'FAILED')),
    error_message text,
    started_at timestamptz,
    finished_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (requested_end_date IS NULL OR requested_end_date >= requested_start_date)
);

CREATE TABLE crawl_scopes (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    crawl_run_id uuid NOT NULL REFERENCES crawl_runs(id),
    club_id bigint NOT NULL REFERENCES clubs(id),
    schedule_date date NOT NULL,
    status varchar(20) NOT NULL CHECK (status IN ('PENDING', 'RUNNING', 'SUCCEEDED', 'FAILED', 'NOT_AVAILABLE')),
    source_url text NOT NULL,
    attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
    record_count integer CHECK (record_count >= 0),
    http_status integer,
    error_code varchar(100),
    error_message text,
    fetched_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (crawl_run_id, club_id, schedule_date)
);

CREATE TABLE sessions (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    club_id bigint NOT NULL REFERENCES clubs(id),
    session_date date NOT NULL,
    start_time time NOT NULL,
    end_time time,
    course_id bigint NOT NULL REFERENCES courses(id),
    course_display_name varchar(200) NOT NULL,
    instructor_id bigint REFERENCES instructors(id),
    instructor_display_name varchar(150),
    classroom_id bigint REFERENCES classrooms(id),
    classroom_display_name varchar(150),
    is_exclusive boolean NOT NULL DEFAULT false,
    is_paid boolean NOT NULL DEFAULT false,
    is_substitute boolean NOT NULL DEFAULT false,
    source_session_key varchar(300) NOT NULL,
    source_url text NOT NULL,
    raw_payload jsonb,
    crawl_scope_id bigint NOT NULL REFERENCES crawl_scopes(id),
    source_fetched_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (end_time IS NULL OR end_time > start_time),
    UNIQUE (club_id, session_date, source_session_key)
);

CREATE INDEX sessions_date_time_idx ON sessions (session_date, start_time);
CREATE INDEX sessions_club_date_time_idx ON sessions (club_id, session_date, start_time);
CREATE INDEX sessions_course_date_idx ON sessions (course_id, session_date);
CREATE INDEX sessions_instructor_date_idx ON sessions (instructor_id, session_date);
CREATE INDEX sessions_classroom_date_idx ON sessions (classroom_id, session_date);
CREATE INDEX clubs_city_active_idx ON clubs (city_id, active);
CREATE INDEX courses_name_trgm_idx ON courses USING gin (normalized_name gin_trgm_ops);
CREATE INDEX classrooms_name_trgm_idx ON classrooms USING gin (normalized_name gin_trgm_ops);
CREATE INDEX cities_name_trgm_idx ON cities USING gin (normalized_name gin_trgm_ops);

INSERT INTO data_sources (code, display_name, base_url)
VALUES ('WORLD_GYM_TW', 'World Gym Taiwan', 'https://www.worldgymtaiwan.com')
ON CONFLICT (code) DO NOTHING;

INSERT INTO categories (source_id, source_key, display_name, normalized_name)
SELECT source.id, item.source_key, item.display_name, item.normalized_name
FROM data_sources source
CROSS JOIN (
    VALUES
        ('AB001', '心肺肌力訓練課程', '心肺肌力訓練課程'),
        ('AB002', '舞動舞蹈課程', '舞動舞蹈課程'),
        ('AB003', '靜態伸展課程', '靜態伸展課程'),
        ('AB005', '基礎樂活課程', '基礎樂活課程'),
        ('AB006', 'Les Mills 國際系統課程', 'les mills 國際系統課程'),
        ('AB007', 'MOSSA國際系統課程', 'mossa國際系統課程'),
        ('CA001', '飛輪心率課程', '飛輪心率課程'),
        ('SX001', 'STUDIO X', 'studio x')
) AS item(source_key, display_name, normalized_name)
WHERE source.code = 'WORLD_GYM_TW'
ON CONFLICT (source_id, source_key) DO UPDATE SET
    display_name = EXCLUDED.display_name,
    normalized_name = EXCLUDED.normalized_name,
    updated_at = now();
