CREATE TABLE IF NOT EXISTS contribution_uploads (
    id uuid PRIMARY KEY,
    contributor_id uuid NOT NULL REFERENCES users(id),
    file_name text NOT NULL CHECK (length(file_name) BETWEEN 1 AND 255),
    mime_type text NOT NULL CHECK (mime_type = 'application/pdf'),
    size_bytes bigint NOT NULL CHECK (size_bytes BETWEEN 5 AND 20971520),
    storage_id uuid NOT NULL UNIQUE,
    status text NOT NULL DEFAULT 'created'
        CHECK (status IN ('created', 'uploaded', 'submitted', 'failed')),
    sha256 text UNIQUE CHECK (sha256 IS NULL OR sha256 ~ '^[0-9a-f]{64}$'),
    failure_reason text,
    expires_at timestamptz NOT NULL,
    uploaded_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT contribution_upload_completion_consistency CHECK (
        (status IN ('created', 'failed') AND uploaded_at IS NULL)
        OR
        (status IN ('uploaded', 'submitted') AND uploaded_at IS NOT NULL AND sha256 IS NOT NULL)
    )
);

CREATE INDEX IF NOT EXISTS contribution_uploads_owner_created_idx
    ON contribution_uploads (contributor_id, created_at DESC);
CREATE INDEX IF NOT EXISTS contribution_uploads_expiry_idx
    ON contribution_uploads (expires_at)
    WHERE status <> 'submitted';

CREATE TABLE IF NOT EXISTS contributions (
    id uuid PRIMARY KEY,
    resource_id uuid NOT NULL UNIQUE,
    contributor_id uuid NOT NULL REFERENCES users(id),
    upload_id uuid NOT NULL UNIQUE REFERENCES contribution_uploads(id),
    title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 200),
    institution_id uuid NOT NULL REFERENCES institutions(id),
    programme_id uuid NOT NULL,
    semester smallint NOT NULL CHECK (semester > 0),
    course_id uuid NOT NULL,
    type text NOT NULL CHECK (type IN ('notes', 'pyq', 'lab')),
    format text NOT NULL CHECK (format IN ('handwritten', 'typed', 'scanned')),
    unit_ids uuid[] NOT NULL DEFAULT '{}',
    rights_declaration boolean NOT NULL CHECK (rights_declaration),
    rights_basis text NOT NULL CHECK (length(trim(rights_basis)) BETWEEN 1 AND 2000),
    source_url text,
    exam_year integer,
    exam_type text,
    is_solved boolean,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'rejected')),
    rejection_reason text,
    reviewed_by uuid REFERENCES users(id),
    reviewed_at timestamptz,
    points_awarded integer NOT NULL DEFAULT 0 CHECK (points_awarded >= 0),
    submitted_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT contributions_review_consistency CHECK (
        (status = 'pending' AND reviewed_by IS NULL AND reviewed_at IS NULL
            AND rejection_reason IS NULL AND points_awarded = 0)
        OR
        (status = 'approved' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL
            AND rejection_reason IS NULL)
        OR
        (status = 'rejected' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL
            AND rejection_reason IS NOT NULL AND points_awarded = 0)
    ),
    CONSTRAINT contributions_exam_details_consistency CHECK (
        (type = 'pyq' AND exam_year BETWEEN 1900 AND 2200
            AND length(trim(exam_type)) > 0 AND is_solved IS NOT NULL)
        OR
        (type <> 'pyq' AND exam_year IS NULL AND exam_type IS NULL AND is_solved IS NULL)
    )
);

CREATE INDEX IF NOT EXISTS contributions_owner_submitted_idx
    ON contributions (contributor_id, submitted_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS contributions_status_submitted_idx
    ON contributions (status, submitted_at DESC);

CREATE TABLE IF NOT EXISTS contribution_files (
    id uuid PRIMARY KEY,
    contribution_id uuid NOT NULL UNIQUE REFERENCES contributions(id) ON DELETE CASCADE,
    upload_id uuid NOT NULL UNIQUE REFERENCES contribution_uploads(id),
    storage_id uuid NOT NULL UNIQUE,
    file_name text NOT NULL,
    mime_type text NOT NULL CHECK (mime_type = 'application/pdf'),
    size_bytes bigint NOT NULL CHECK (size_bytes BETWEEN 5 AND 20971520),
    sha256 text NOT NULL UNIQUE CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    validation_status text NOT NULL
        CHECK (validation_status IN ('validated', 'failed')),
    validation_error text,
    page_count integer CHECK (page_count IS NULL OR page_count > 0),
    created_at timestamptz NOT NULL DEFAULT now()
);
