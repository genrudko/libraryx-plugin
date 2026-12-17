# ReaderX Suite update mirror

Public read-only release assets:
https://gptadmin.vigilante.website/readerx-updates/suite-update.json

Only the stable manifest and versioned public Suite ZIPs are served.
The mirror never touches /srv/readerxinfra or user WebDAV data.
GitHub branch readerx-suite-updates is canonical. The timer checks it every
five minutes; a failure leaves the last verified release available.
Publish the ZIP first, then replace the manifest atomically. Reject downgrades,
changed same-version artifacts, incorrect size/SHA-256 and invalid archives.
No redirects, credentials or GitHub token are required.

Deployment on v10360:
- /srv/readerx-updates: admin:admin 0755, static public artifacts 0644.
- Install sync_mirror.py to /usr/local/lib/readerx-updates/ (root-owned).
- Seed as admin via --source-dir pointing to a verified release artifacts directory (lock and ZIPs must be admin-owned).
- Insert Caddyfile.fragment only inside gptadmin.vigilante.website, validate and reload.
- Install service/timer under /etc/systemd/system, daemon-reload and enable timer.
- After every release publication, run readerx-update-mirror.service and compare
  both public manifests and archive hashes before reporting release available.

Do not rewrite an existing ZIP in place or expose the source repository, backup
directory, temp files, auth files or catalog snapshot. Retain prior ZIPs so
a client with an earlier manifest can finish the download.
