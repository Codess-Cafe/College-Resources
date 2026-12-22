ALTER TABLE contribution_uploads ADD COLUMN institution_id uuid REFERENCES institutions;
UPDATE contribution_uploads u SET institution_id=c.institution_id FROM contributions c WHERE c.upload_id=u.id;
ALTER TABLE contributions ALTER COLUMN upload_id DROP NOT NULL,
 ADD COLUMN published_at timestamptz,
 ADD COLUMN source_type text NOT NULL DEFAULT 'upload',
 ADD COLUMN drive_id text CHECK (drive_id ~ '^[A-Za-z0-9_-]{10,200}$'),
 ADD CONSTRAINT contribution_source CHECK (
 (source_type='upload' AND upload_id IS NOT NULL) OR
 (source_type='drive' AND upload_id IS NULL AND drive_id IS NOT NULL AND source_url IS NOT NULL));
ALTER TABLE contribution_files ALTER COLUMN upload_id DROP NOT NULL,
 ALTER COLUMN storage_id DROP NOT NULL,
 ADD CHECK ((upload_id IS NULL) = (storage_id IS NULL));

CREATE TABLE contributor_invites (
 email text NOT NULL,
 institution_id uuid NOT NULL REFERENCES institutions,
 assigned_by uuid NOT NULL REFERENCES users,
 PRIMARY KEY(email,institution_id)
);

CREATE FUNCTION claim_contributor_invites(uid uuid) RETURNS void LANGUAGE plpgsql AS $$
DECLARE invitation record;
BEGIN
 FOR invitation IN DELETE FROM contributor_invites i USING users u
   WHERE u.id=uid AND lower(u.email)=i.email AND u.role <> 'admin'
     AND u.status='active' AND EXISTS (SELECT FROM oauth_accounts WHERE user_id=uid AND provider='google')
   RETURNING i.*
 LOOP
   UPDATE users SET role='contributor' WHERE id=uid;
   IF NOT EXISTS (SELECT FROM contributor_institution_assignments WHERE contributor_id=uid
     AND institution_id=invitation.institution_id AND status='active') THEN
     WITH approved AS (
       INSERT INTO institution_access_requests(id,contributor_id,institution_id,status,reviewed_by,reviewed_at)
       VALUES(gen_random_uuid(),uid,invitation.institution_id,'approved',invitation.assigned_by,now()) RETURNING id
     )
     INSERT INTO contributor_institution_assignments(id,contributor_id,institution_id,access_request_id,assigned_by)
     SELECT gen_random_uuid(),uid,invitation.institution_id,id,invitation.assigned_by FROM approved;
   END IF;
 END LOOP;
END $$;
