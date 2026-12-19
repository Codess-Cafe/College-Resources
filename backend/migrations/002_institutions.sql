CREATE TABLE IF NOT EXISTS institutions (
    id uuid PRIMARY KEY,
    name text NOT NULL,
    short_name text NOT NULL,
    slug text NOT NULL,
    website_url text NOT NULL,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT institutions_slug_format
        CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$')
);

CREATE UNIQUE INDEX IF NOT EXISTS institutions_slug_unique
    ON institutions (lower(slug));

CREATE INDEX IF NOT EXISTS institutions_active_name_idx
    ON institutions (is_active, lower(name));
