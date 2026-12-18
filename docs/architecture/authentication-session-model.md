# Authentication session model

The existing ERD's `Session` entity belongs to AI conversations: it references a
course and resource file and records a session type. It is not suitable for
authentication tokens and remains unchanged.

Authentication reuses the existing `users` and `oauth_accounts` entities.
Google accounts are matched by `oauth_accounts.provider_account_id` (the stable
Google `sub`), never by email alone. The migration adds `auth_sessions` as a
separate entity containing only hashes of opaque access and refresh tokens,
expiry timestamps, and revocation state. The refresh token itself is returned
only to native clients for secure-storage persistence; browser refresh tokens
are sent in an HttpOnly cookie.

Apply `backend/migrations/001_authentication.sql` to a PostgreSQL database before
starting the API. The migration uses the existing ERD identity fields and adds
the authentication-specific session table without repurposing the AI session.

Configure backend values from `backend/.env.example`. The Flutter app reads
`STUDY_HUB_API_BASE_URL` and (for native builds) `GOOGLE_SERVER_CLIENT_ID` from
Dart defines. Replace the web client ID placeholder in `frontend/web/index.html`
with the configured public Google Web OAuth client ID. Production API traffic
must use HTTPS; configure the frontend origin and cookie `SameSite` policy for
the deployment topology.
