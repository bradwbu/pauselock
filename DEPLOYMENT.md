# Pauselock deployment checklist

## Before deploying the security update

- [ ] Back up `/opt/pauselock/data` on the production server.
- [ ] Check whether `users.json` still contains the historical default administrator with the SHA-256 hash of `admin123`. The updated server disables this account automatically when it starts.
- [ ] Set a strong replacement administrator password before deployment (see recovery below). Do not put the password in Git or the workflow file.
- [ ] Plan to invalidate historical bearer tokens if the default credentials may have been exposed. Move the old `tokens.json` out of the data directory only after a verified backup and planned user sign-out.
- [ ] Ensure the runtime account can create and modify the configured data directory.
- [ ] Review the current Nginx and systemd configuration; they are not managed by this repository's test suite.

## Initial administrator bootstrap

The server no longer creates `admin@pauselock.pro` / `admin` / `admin123`.

For a **new deployment with no users**, set these environment variables in the service's protected environment configuration:

```sh
PAUSELOCK_ADMIN_USERNAME=admin
PAUSELOCK_ADMIN_EMAIL=admin@example.com
PAUSELOCK_ADMIN_PASSWORD=replace-with-a-long-random-secret
PAUSELOCK_DATA_DIR=/opt/pauselock/data
```

The password must contain at least 12 characters. Use a generated secret of 24 or more characters. It is used only to create the first account and should not be committed to the repository.

The current bootstrap code creates an administrator only when the user store is empty. To recover an existing deployment with only a disabled/default administrator, create the replacement administrator using a documented administrative recovery process or a temporary, empty recovery store. Do **not** delete the production user file to force bootstrap without a verified backup. After creating the replacement account, remove the bootstrap password from the service environment and restart the service.

## Storage

`PAUSELOCK_DATA_DIR` controls where users, sessions, and announcements are stored.

- Linux default: `/opt/pauselock/data`
- Windows development default: `%LOCALAPPDATA%\Pauselock`
- Files are written using a temporary file and atomic rename within the data directory.
- Current storage is JSON, not a distributed database. The server serializes requests and writes, and `pauselock.lock` prevents a second API process from sharing the directory. Use a transactional database before horizontal scaling.

## Network and request throttling

- Set `PAUSELOCK_ENV=production` to disable implicit localhost CORS access.
- `PAUSELOCK_ALLOWED_ORIGINS` defaults to `https://pauselock.pro`. Supply a comma-separated allowlist if additional trusted frontends are needed.
- Set `PAUSELOCK_TRUST_PROXY=true` only when the backend is exclusively reachable through a trusted reverse proxy that overwrites `X-Forwarded-For`. Otherwise leave it unset/false so clients cannot spoof throttling identities.
- Sensitive authentication, Steam-linking, and admin mutations have per-IP throttling. It is process-local, not shared across multiple deployments.

## Release verification

From `pauselock-server`:

```sh
dart pub get
dart analyze
dart test
dart compile exe bin/server.dart -o pauselock_serve
```

From `pauselock-app`:

```sh
flutter pub get
flutter analyze
flutter test
flutter build web --release
```

The current Flutter 3.50.4 SDK reports informational Material-import deprecations. Until those are resolved or deliberately suppressed, use `flutter analyze --no-fatal-infos` for CI only if the team accepts that policy; the release build must still succeed.

## Post-deployment smoke checks

- [ ] `GET /api/hero/all` returns live heroes, real wins/losses, calculated tiers, and `refreshedAt`; `POST /api/hero/refresh` returns new upstream data.
- [ ] Old voting and manual tier-override routes return `404`.
- [ ] Upstream API/DNS connectivity is verified from the production host; failures must not display demo content.
- [ ] Anonymous `GET /api/admin/users` returns `401`.
- [ ] An authenticated ordinary user receives `403` for administrator endpoints.
- [ ] Historical `admin` / `admin123` login no longer works.
- [ ] A replacement administrator can sign in and access `/admin`.
- [ ] Registration and login work with a long test password.
- [ ] Repeated incorrect logins return `429` and a `Retry-After` header.
- [ ] Restart the service and confirm users, roles, and announcements persist.
- [ ] Verify fallback/live-data behavior and primary web pages in Chrome and a narrow mobile viewport.

## Rollback and recovery

1. Stop the `pauselock` service.
2. Preserve the current data directory before changing it.
3. Restore the previous backend binary and web build if required.
4. Restore the data backup only when the rollback target understands that data format.
5. Restart and repeat the smoke checks.

**Compatibility note:** this update preserves legacy password verification and upgrades hashes on successful login. Reverting to a server that only supports legacy SHA-256 will make newly created or migrated Argon2id accounts unable to authenticate. Keep a migration plan rather than relying on a blind rollback.
