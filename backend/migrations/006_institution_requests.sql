CREATE TABLE IF NOT EXISTS institution_requests (
    id uuid PRIMARY KEY,
    student_user_id uuid NOT NULL REFERENCES users(id),
    student_name_snapshot text NOT NULL CHECK (length(trim(student_name_snapshot)) >= 1),
    student_email_snapshot text NOT NULL CHECK (length(trim(student_email_snapshot)) >= 1),
    college_name text NOT NULL CHECK (length(trim(college_name)) BETWEEN 2 AND 100),
    branch_name text NOT NULL CHECK (length(trim(branch_name)) BETWEEN 2 AND 100),
    semester smallint NOT NULL CHECK (semester BETWEEN 1 AND 8),
    subject_name text CHECK (subject_name IS NULL OR length(trim(subject_name)) BETWEEN 2 AND 120),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'in_review', 'added', 'rejected', 'duplicate')),
    review_notes text CHECK (review_notes IS NULL OR length(review_notes) <= 2000),
    linked_institution_id uuid REFERENCES institutions(id),
    duplicate_of_request_id uuid REFERENCES institution_requests(id),
    reviewed_by uuid REFERENCES users(id),
    reviewed_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT institution_requests_review_consistency CHECK (
        (status = 'pending' AND reviewed_by IS NULL AND reviewed_at IS NULL)
        OR
        (status <> 'pending' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL)
    ),
    CONSTRAINT institution_requests_added_link_check CHECK (
        (status = 'added' AND linked_institution_id IS NOT NULL)
        OR
        (status <> 'added')
    ),
    CONSTRAINT institution_requests_not_self_duplicate CHECK (
        duplicate_of_request_id IS NULL OR duplicate_of_request_id <> id
    )
);

-- Prevent identical active requests by the same student while allowing
-- different students to request the same college to measure demand.
CREATE UNIQUE INDEX IF NOT EXISTS institution_requests_unique_active_per_student_idx
    ON institution_requests (
        student_user_id,
        lower(trim(college_name)),
        lower(trim(branch_name)),
        semester,
        coalesce(lower(trim(subject_name)), '')
    )
    WHERE status IN ('pending', 'in_review');

CREATE INDEX IF NOT EXISTS institution_requests_status_created_idx
    ON institution_requests (status, created_at DESC);

CREATE INDEX IF NOT EXISTS institution_requests_student_created_idx
    ON institution_requests (student_user_id, created_at DESC);
