# VPS environments

Pauselock development and deployments run on the VPS. Do not use a local PC as
a development checkout or as a deployment target.

| Environment | Domain | Branch | Source | API | Persistent data |
| --- | --- | --- | --- | --- | --- |
| Production | https://pauselock.pro | `main` | `/opt/pauselock/production` | `127.0.0.1:8080` | `/var/lib/pauselock/production` |
| Testing | https://testing.pauselock.pro | `testing` | `/opt/pauselock/testing` | `127.0.0.1:8081` | `/var/lib/pauselock/testing` |

The two APIs have separate Unix users, environment files, data directories, and
systemd services. Nginx serves each Flutter build and proxies `/api/` to only
its own backend. Neither API port is exposed publicly.

## Daily development

Work in the testing checkout on the VPS, not on a PC:

```sh
ssh admin@pauselock.pro
cd /opt/pauselock/testing
git status
# Edit, review and test.
export PATH=/opt/flutter/bin:$PATH
(cd pauselock-server && dart analyze lib test && dart test)
(cd pauselock-app && flutter test && flutter analyze --no-fatal-infos)
git add -A
git commit -m "Describe the change"
git push origin testing
bash deploy/deploy.sh testing
```

`deploy.sh` refuses a dirty source tree, checks out the selected branch, builds
new API and web artifacts before activating them, and restarts only the selected
environment. Keep source checkouts free of credentials and generated data.

After testing, merge `testing` into `main` and run
`bash deploy/deploy.sh production` from `/opt/pauselock/production`.

## Secrets and initial administrator

Environment files are root-owned and readable only by their service account:
`/etc/pauselock/production.env` and `/etc/pauselock/testing.env`.
`PAUSELOCK_ADMIN_PASSWORD` is required only when bootstrapping a completely new
empty account store. Store generated initial credentials in a password manager;
they are never committed to Git. Remove the bootstrap password from the
environment file and restart the service after verifying the initial admin login.

The migration starts with fresh, separate production and testing account stores;
the local Windows test account is not a production administrator.

## Operations

```sh
systemctl status pauselock-api-production
systemctl status pauselock-api-testing
journalctl -u pauselock-api-production -n 100
journalctl -u pauselock-api-testing -n 100
sudo certbot certificates
sudo nginx -t
curl -fsS https://pauselock.pro/api/health
curl -fsS https://testing.pauselock.pro/api/health
```

Flutter SDK 3.50.4 (Dart 3.14.4) is installed at `/opt/flutter`. Nginx, Certbot,
and the API services are enabled at boot. Certificates renew through the
standard Certbot timer. The deployment script does not rotate or change
certificates.

## Storage and rollback

Users, bearer tokens, and announcements are JSON files. They are isolated by
environment and excluded from Git. Back up `/var/lib/pauselock` before changing
storage code or scaling the service; the process lock permits one API process
per data directory.

The deployment script keeps a backup of the previous API binary and web build
under `/opt/pauselock/backups`. To roll back, stop only the affected API,
restore its backup artifacts, restart that service, and run the health checks.
Do not overwrite either environment's data without a verified backup.
