CREATE TABLE institution_access_requests (
    id uuid PRIMARY KEY,
    contributor_id uuid NOT NULL REFERENCES users(id),
    institution_id uuid NOT NULL REFERENCES institutions(id),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'rejected')),
    requested_at timestamptz NOT NULL DEFAULT now(),
    review_notes text,
    reviewed_by uuid REFERENCES users(id),
    reviewed_at timestamptz,
    CONSTRAINT institution_access_request_review_consistency CHECK (
        (status = 'pending' AND reviewed_by IS NULL AND reviewed_at IS NULL)
        OR
        (status <> 'pending' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL)
    )
);

CREATE UNIQUE INDEX institution_access_requests_one_pending_idx
    ON institution_access_requests (contributor_id, institution_id)
    WHERE status = 'pending';

CREATE INDEX institution_access_requests_status_requested_idx
    ON institution_access_requests (status, requested_at DESC);

CREATE TABLE contributor_institution_assignments (
    id uuid PRIMARY KEY,
    contributor_id uuid NOT NULL REFERENCES users(id),
    institution_id uuid NOT NULL REFERENCES institutions(id),
    access_request_id uuid NOT NULL UNIQUE REFERENCES institution_access_requests(id),
    status text NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'revoked')),
    assigned_by uuid NOT NULL REFERENCES users(id),
    assigned_at timestamptz NOT NULL DEFAULT now(),
    revoked_by uuid REFERENCES users(id),
    revoked_at timestamptz,
    CONSTRAINT contributor_assignment_revocation_consistency CHECK (
        (status = 'active' AND revoked_by IS NULL AND revoked_at IS NULL)
        OR
        (status = 'revoked' AND revoked_by IS NOT NULL AND revoked_at IS NOT NULL)
    )
);

CREATE UNIQUE INDEX contributor_assignments_one_active_idx
    ON contributor_institution_assignments (contributor_id, institution_id)
    WHERE status = 'active';

CREATE INDEX contributor_assignments_contributor_idx
    ON contributor_institution_assignments (contributor_id, status, assigned_at DESC);
