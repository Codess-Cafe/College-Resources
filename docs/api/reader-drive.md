# Proposed resource metadata

Add an optional nullable URI string `driveUrl` to the student Resource response
for an approved external Google Drive sharing link. Omit it when unavailable.
The reader accepts HTTPS links on drive.google.com and opens them externally.
This field is independent of temporary PDF access URLs and contribution sources.
The current OpenAPI contract remains unchanged.
