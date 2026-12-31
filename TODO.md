# Pauselock TODO & Roadmap

Last reviewed: 2026-12-30

Local verification on 2026-12-30 used Flutter 3.50.4 / Dart 3.14.4: **31 backend tests and 13 frontend tests pass**, backend analysis is clean, and the release web build succeeds. Frontend analysis reports informational deprecation notices only. The direct upstream smoke check succeeded with 44 live heroes using the supported `v1/assets/heroes` endpoint. Production deployment has not been performed or verified.

## Current baseline

- Flutter Web frontend with responsive navigation and pages for home, players, stats, heroes, lore, builds, leaderboards, accounts, and administration.
- Hand-written Dart JSON API serving requests from `pauselock-server/lib/server.dart`.
- Live-only Deadlock API integration with timestamped caches, explicit upstream failures, and forced refresh.
- Account registration/login, profile editing, password changes, and manual Steam ID linking.
- Admin user management and announcements. Voting and manual tier overrides were removed; tiers are derived only from API wins/losses.
- Browser-local favorites and JSON-file persistence for selected server-side data.
- GitHub Actions workflow for analysis, tests, and deployment to a Debian/Nginx host.

**Current stage:** functional early MVP; not yet production-ready.

## Delivery principles

1. Protect users and deployed environments before adding features.
2. Make existing features correct and testable before expanding scope.
3. Keep live, fallback, and unavailable data clearly distinguishable.
4. Prefer one active backend architecture and one source of truth for persistence.
5. Every completed phase should pass analysis, automated tests, and a browser smoke test.
6. Update this file when scope changes; move completed work into the release history rather than silently removing unfinished tasks.

---

## P0 — Security and production blockers

Complete these before treating a public deployment as production-ready.

### Authentication and authorization

- [x] Remove the hard-coded `admin@pauselock.pro` / `admin` / `admin123` bootstrap credentials and disable an unchanged historical default on startup.
- [ ] **Manual deployment task:** audit production credentials, create a replacement administrator, and invalidate historical bearer tokens as described in `DEPLOYMENT.md`.
- [x] Require an explicitly configured bootstrap-admin secret of at least 12 characters on an empty user store.
- [x] Replace fast SHA-256 with Argon2id using per-password salts; derivation runs off the request isolate.
- [x] Migrate legacy password hashes after successful login.
- [x] Add login throttling/backoff with `429` and `Retry-After`.
- [x] Add bounded per-IP throttling for login, registration, password changes, Steam links, and admin mutations.
- [x] Enforce authorization server-side for protected routes and allowlist user roles and hero tiers.
- [x] Prevent administrators from deleting or demoting the final active administrator.
- [x] Return consistent `400`, `401`, `403`, `404`, `405`, `409`, `413`, and `429` responses for implemented validation/auth paths.
- [x] Restrict CORS to trusted origins with production-safe defaults and configurable localhost development.
- [x] Clear rejected browser sessions from memory and browser storage on `401`; add a global `/auth` redirect for remaining guarded screens.
- [x] Move bootstrap credentials and storage configuration to environment variables; no runtime secret is committed.
- [x] Add `DEPLOYMENT.md` with HTTPS/log/backup/credential checks and rollback compatibility notes.

### Routing and request handling

- [x] Register static `/hero/*` operations before the `/hero/<id>` route.
- [x] Restrict ID routes to exact numeric segments; unknown static paths no longer fall through as hero IDs.
- [ ] Extract the switch-based routing into a dedicated router for easier method and middleware management; validation is centralized in `request_validation.dart` pending that refactor.
- [x] Move JSON body decoding inside request error handling and return `400` for malformed/non-object bodies.
- [x] Add a 64 KiB request-body limit, 15-second body-read timeout, and 15-second upstream HTTP timeouts.
- [x] Validate credentials, profile fields, IDs, tiers, announcements, roles, query limits, sorting, regions, and booleans.
- [x] Add real HTTP regression tests for live hero metrics, tiers, refresh behavior, removed voting routes, auth status codes, malformed bodies, and throttling.

### Data safety

- [x] Make persistence configurable through `PAUSELOCK_DATA_DIR` with a Windows development default.
- [x] Propagate storage errors to the API rather than returning success after a failed write.
- [x] Use temporary files and atomic rename for JSON writes; concurrent request serialization and multi-process protection remain open.
- [x] Serialize HTTP requests and registration/storage mutations; add unique temporary files, Windows-safe replacement, and a data-directory process lock.
- [ ] Migrate to a transactional database for richer queries, durable distributed throttling, and horizontal scaling.
- [x] Persist role updates, password migration, last-login timestamps, and other auth mutations.
- [ ] Exercise backup/restore against a production-like staging environment; procedures are documented in `DEPLOYMENT.md`.

**P0 exit criteria:** no default credentials; sensitive routes are rate-limited and authorization-tested; voting works; malformed requests receive safe responses; durable writes are verified; a clean production configuration is documented.

---

## P1 — Correctness, architecture, and reliable local development

### Choose and document the backend architecture

- [ ] Decide whether Serverpod or the hand-written `HttpServer` is the long-term backend.
- [ ] Recommended near-term path: keep the working HTTP API, introduce proper routing/service boundaries, and remove unused Serverpod runtime scaffolding. Re-evaluate Serverpod only if its RPC/database features are intentionally adopted.
- [ ] Remove or update unused MySQL, Redis, JWT, migration, and CORS configuration so the documentation matches actual behavior.
- [ ] Separate HTTP transport, request validation, business logic, upstream integration, and persistence into testable units.
- [ ] Keep one canonical model/mapping layer and remove duplicated legacy endpoint behavior when no longer needed.

### Correct data semantics

- [x] Do not label favorite counts as matches played, uses, or weekly match activity.
- [x] Remove live build `winRate` and `matchesPlayed` placeholders; expose favorite counts instead.
- [x] Rename "Pro Builds" to "Featured Builds" and remove implied professional verification.
- [x] Rename homepage/build metrics to match the upstream analytics time window; do not imply daily/lifetime totals without evidence.
- [ ] Define rank/MMR mappings from authoritative upstream semantics rather than assumptions.
- [x] Remove all demo/seed data; rely exclusively on real Deadlock API responses.
- [x] Display real wins, losses, win rates, pick rates, ban rates, and match counts from upstream analytics.
- [x] Derive S+/S/A/B/C hero tiers from win/loss data with small-sample smoothing; remove voting and manual tier overrides.
- [x] Add manual live refresh with upstream cache bypass and last-fetched elapsed-time display.
- [x] Return explicit live-data errors instead of substituting demo content.
- [ ] Extend provenance and stale/unavailable states to items, players, leaderboards, and global statistics.
- [ ] Replace swallowed exceptions and blanket `null`/empty responses with typed errors and useful UI states.
- [ ] Add structured logging that excludes passwords, bearer tokens, and other sensitive values.

### Persistence and account data

- [ ] Select a database for users, sessions, and announcements.
- [ ] Add schema migrations, uniqueness constraints, and transactional writes.
- [ ] Synchronize favorite heroes/builds with authenticated accounts; retain a deliberate guest/local-storage path.
- [ ] Define behavior when local guest favorites and account favorites merge.
- [ ] Persist Steam links only after ownership is verified (see Steam OpenID/OAuth work below), or clearly label manual IDs as unverified.
- [ ] Add account/session lifecycle behavior: token expiry, logout everywhere as needed, role-change invalidation, and deleted-user cleanup.

### Developer experience and tests

- [x] Install Flutter/Dart locally (Flutter 3.50.4 / Dart 3.14.4) and enable web support.
- [ ] Pin supported Dart and Flutter versions and record them in the repository.
- [ ] Resolve or intentionally suppress the 21 Material-import deprecation notices introduced by Flutter 3.50.4 so `flutter analyze` exits successfully.
- [ ] Make a clean checkout runnable locally with documented commands and environment examples.
- [ ] Add local Nginx/proxy-equivalent configuration or a single development command for frontend and backend.
- [x] Replace placeholder client tests with deterministic mocked HTTP tests for URLs, caching, response parsing, fallbacks, errors, and timeouts.
- [x] Replace live-upstream unit tests with deterministic mocks; add separately invoked live smoke tests before deployment.
- [x] Add deterministic authentication, authorization, HTTP routing, validation, hashing, throttling, and persistence tests; extend coverage to data mapping/fallbacks and frontend HTTP behavior.
- [ ] Add widget tests for loading, empty, error, stale-data, signed-in, and signed-out states.
- [ ] Add browser smoke tests for desktop and mobile navigation and primary user flows.
- [ ] Ensure backend analysis/tests and frontend analysis/tests pass locally and in CI.

**P1 exit criteria:** a new developer can run the project from the README; the active architecture is unambiguous; core API behavior is covered by deterministic tests; UI labels accurately describe the underlying data.

---

## P2 — Complete the core product

### Player profiles and statistics

- [ ] Display per-player, per-hero win rate, games, and KDA in the profile instead of placeholder dashes.
- [ ] Add loading, empty, private/unavailable, upstream-error, and stale-data states to player pages.
- [ ] Clarify the time window represented by aggregated match statistics.
- [ ] Add match-history pagination or bounded incremental loading.
- [ ] Make selected player routes and profile navigation consistent and shareable.
- [ ] Verify mobile layouts for statistics, leaderboards, profile tabs, and account settings.

### Heroes, abilities, and lore

- [ ] Fetch and display real ability names, descriptions, icons, cooldowns, ranges, durations, and scaling where available.
- [ ] Handle missing/upstream-changed ability data without hiding the whole hero page.
- [ ] Verify hero types, roles, complexity, tier labels, and rank presentation.
- [x] Replace voting with deterministic win/loss-derived tiers and show observed win rate versus tier score.
- [ ] Deduplicate tier-color/label/rank definitions into shared constants.
- [ ] Audit lore availability and provide intentional empty states.

### Builds

- [ ] Implement an authenticated build-creation flow using the active backend and persistent storage.
- [ ] Add build editing/deletion restricted to owners and authorized moderators.
- [ ] Define item ordering, category ordering, ability/talent order, notes, tags, and versioning.
- [ ] Validate that items belong to valid purchasable categories and preserve unknown IDs safely.
- [ ] Implement the build-search button or remove it until search exists.
- [ ] Add search, hero filtering, reliable sorting, and pagination.
- [ ] Ensure build detail, hero build tabs, and saved builds use the same item-resolution logic.
- [ ] Provide meaningful author attribution instead of placeholder professional-player labels.

### Accounts and Steam integration

- [ ] Add verified Steam sign-in/linking using Steam's supported authentication flow.
- [ ] Protect the linking callback with state/nonce validation and prevent account takeover through relinking.
- [ ] Define behavior when one Steam account is associated with multiple Pauselock identities.
- [ ] Add email verification and password-reset flows if email/password accounts remain public-facing.
- [ ] Refresh the authenticated profile on startup instead of trusting cached browser data indefinitely.
- [ ] Use secure, appropriately scoped session storage for the web platform.

### Admin and announcements

- [ ] Show operation results for user role changes, deletions, and announcements; do not reload as though every mutation succeeded.
- [ ] Add confirmation and safeguards for destructive user administration.
- [ ] Ensure moderators receive only the permissions intended for their role.
- [ ] Show read-only live tier inputs/outcomes in admin without sequential vote-stat requests.
- [ ] Add pagination/search to user administration.
- [ ] Add an audit log for privileged changes.

**P2 exit criteria:** core advertised features work end to end with durable data, verified account linking, complete primary states, and no known placeholder metrics presented as real.

---

## P3 — Quality, performance, and production operations

### Performance and resilience

- [ ] Centralize HTTP clients and add configurable connection/request timeouts and limited retries for idempotent upstream calls.
- [ ] Coalesce duplicate upstream requests and avoid repeated full hero/item fetches per page.
- [ ] Add bounded cache sizes, cache invalidation policy, and stale-while-revalidate behavior where appropriate.
- [ ] Prevent cache stampedes and handle upstream rate limits explicitly.
- [ ] Replace sequential network waterfalls with safe parallel requests.
- [ ] Cache immutable build artifacts appropriately while keeping HTML update-safe; avoid disabling caching for every static asset.
- [ ] Profile Flutter Web startup, scrolling, image loading, and mobile responsiveness.
- [ ] Reduce oversized page widgets by extracting reusable components and view-state/controller logic.

### Accessibility and UX consistency

- [ ] Complete responsive layouts rather than relying on fixed grids, rows, and card widths at narrow sizes.
- [ ] Add keyboard focus, semantic labels/tooltips, accessible touch targets, and visible focus states to custom gesture controls.
- [ ] Verify contrast and reduced-motion behavior.
- [ ] Standardize loading, empty, error, retry, success, and stale-data components.
- [ ] Replace custom `GestureDetector` navigation/actions with accessible buttons or ink responses where appropriate.
- [ ] Align visual styling across newer profile/hero pages and older home/builds/admin pages.

### CI/CD and observability

- [ ] Add deployment health checks and automatic rollback/failure handling.
- [ ] Do not mark a deployment successful until backend and frontend smoke checks pass.
- [ ] Run deployment only from verified release commits; document rollback and backup steps.
- [ ] Add runtime health/readiness checks that do not depend exclusively on an upstream service.
- [ ] Add privacy-conscious error reporting and metrics for latency, upstream failures, fallbacks, and authentication failures.
- [ ] Add dependency update and vulnerability scanning workflows.
- [ ] Verify branch protection and required CI checks for `main`.
- [ ] Add an Apache/MIT license file only after confirming the intended license; the README currently claims MIT without a checked-in license file.
- [ ] Review third-party API terms, attribution, privacy implications, and user-data retention requirements.

**P3 exit criteria:** repeatable deploy/rollback, useful operational diagnostics, acceptable mobile/desktop performance, accessible primary flows, and documented maintenance procedures.

---

## Suggested implementation sequence

| Milestone | Scope | Deliverable |
|---|---|---|
| **M0: Safety patch** | Default admin, password hashing, rate limits, hero route order, request validation, storage failures | Small security/correctness release with regression tests and deployed-credential audit |
| **M1: Trustworthy MVP** | Backend decision, environment configuration, real persistence, typed errors, honest metrics, deterministic tests | Clean local setup and reliable CI; no misleading demo data presented as live |
| **M2: Complete core workflows** | Verified Steam linking, synchronized favorites, real ability details, player hero stats, build search and creation | End-to-end user accounts, discovery, personalization, and build management |
| **M3: Production hardening** | Responsive/accessibility pass, caching/timeouts, admin audit controls, health checks, rollback, observability | Production candidate with operational runbooks and browser smoke coverage |
| **M4: Iterative enhancements** | Match filters/trends, richer build metadata, additional analytics and social features | Data-driven enhancements only after core correctness and retention goals are validated |

## Next implementation batch

1. Perform the production credential/session audit in `DEPLOYMENT.md` and configure CORS/proxy trust.
2. Resolve frontend analysis notices and pin CI SDK versions.
3. Decide on custom HTTP routing versus Serverpod and remove unused configuration/scaffolding.
4. Extend typed errors and provenance to player, item, leaderboard, and global-stat data.
5. Add widget/browser smoke tests for desktop/mobile, authentication, refresh, and live-data error states.
6. Select transactional persistence for multi-process durability and synchronized favorites.
7. Implement build search and verified Steam account linking before custom build creation.

## Explicitly deferred until the foundation is stable

- Additional social features, comments, or build voting.
- Advanced match analytics, charts, and historical trends.
- Premium features or monetization.
- Native mobile applications.
- Large visual redesigns unrelated to usability or accessibility.

## Release history / completed milestones

### 2026-12-30 — P0 security/routing batch (local implementation)

- Removed default administrator creation and added startup protection for an unchanged historical default.
- Added Argon2id password hashing, legacy-hash migration, generic login errors, and login throttling.
- Corrected hero voting routes and restricted numeric resource routes.
- Added request/body validation, body limits, upstream timeouts, and explicit authentication/authorization status codes.
- Added configurable atomic JSON persistence and surfaced write failures to the HTTP layer.
- Added 16 new backend tests.

### 2026-12-30 — P0 hardening and P1 correctness continuation

- Added bounded per-IP throttling for sensitive mutations, trusted-origin CORS, and opt-in proxy-header trust.
- Added comprehensive credential/profile/query validation.
- Serialized HTTP requests and concurrent registrations/storage writes; added a process lock for the JSON data directory.
- Corrected live build metrics and renamed the pro-build presentation to featured builds.
- Added live/demo provenance to hero/build/player responses and visible fallback notices on hero/build pages.
- Restored existing votes and added vote failure handling.
- Replaced live/placeholder tests with deterministic mocked tests.
- **28 backend tests and 13 frontend tests pass**; backend analysis is clean.
- Backend analysis is clean. Frontend analysis still has 21 known Material deprecation notices.
- Added deployment/bootstrap/recovery instructions in `DEPLOYMENT.md`.

**Not deployed or verified against production.** The credential/session audit in `DEPLOYMENT.md` remains required.

### 2026-12-30 — Live-only data and win/loss tiers

- Removed all seed heroes, builds, players, and items, plus the unused endpoint registration files.
- Removed hero voting, blended tiers, and admin tier overrides throughout backend, frontend, and admin UI.
- Hero tiers now use only actual wins/losses: `(wins + 500) / (wins + losses + 1000) * 100`, with S+ ≥ 54, S ≥ 52, A ≥ 50, B ≥ 47, and C below 47.
- Observed win rate remains the direct upstream win/loss ratio; smoothing applies only to tier assignment.
- Added `POST /hero/refresh`, five-minute timestamped caches, and relative "Live data refreshed …" UI.
- Upstream failures return explicit `502`/`504` responses rather than demo content.
- Announcement startup migration now uses the requested win/loss-only message.
- **31 backend tests and 13 frontend tests pass**; backend analysis is clean and the web release build succeeds.
- Switched asset fetching to the supported `v1/assets/heroes` route; a direct upstream smoke check returned 44 live heroes with real metrics and tier assignments. Production deployment remains a separate check.
