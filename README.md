# Pauselock - Deadlock Stats Tracker

A modern web application for tracking Deadlock game statistics, builds, and player profiles.

## Features

- **Player Stats**: View your stats and other players' stats
- **Hero Browser**: Browse all heroes with stats and meta information
- **Build System**: Discover live builds and save favorites locally
- **Leaderboards**: Track top players across regions
- **Live Hero Analytics**: Real win, loss, pick, and ban rates with manual refresh and last-fetch timestamps
- **Data-derived Tiers**: S+/S/A/B/C assigned only from API win/loss statistics
- **User Accounts**: Save favorite builds and track your progress
- **Modern Design**: Dark interface with responsive navigation

## Tech Stack

### Backend
- **Dart HTTP server** - Lightweight JSON API using live upstream responses
- **Deadlock API** - Sole data source (https://deadlock-api.com/). Demo/seed fallbacks have been removed; upstream failures return explicit errors.

### Frontend
- **Flutter Web** - Dart frontend framework
- **go_router** - Navigation
- **glassmorphism** - Glass effect widgets
- **google_fonts** - Typography

## Setup Instructions

### Prerequisites
- Flutter SDK 3.50.4 stable (includes Dart 3.14.4)
- Chrome or Edge for Flutter Web development

The Windows SDK used for this checkout is installed at `C:\Users\bradl\flutter` and added to the user `PATH`. Restart your terminal or editor after installing Flutter.

### Backend Setup

1. Navigate to the server directory:
```bash
cd pauselock-server
```

2. Install dependencies:
```bash
dart pub get
```

3. Run the server:
```bash
dart bin/server.dart
```

### Frontend Setup

1. Navigate to the app directory:
```bash
cd pauselock-app
```

2. Install dependencies:
```bash
flutter pub get
```

3. Run the web app:
```bash
flutter run -d chrome
```

## Project Structure

```
pauselock/
├── pauselock-server/     # Dart JSON API backend
│   ├── lib/
│   │   ├── server.dart
│   │   └── src/
│   │       ├── endpoints/
│   │       ├── models/
│   │       └── services/
│   └── config/
│
└── pauselock-app/        # Flutter frontend
    ├── lib/
    │   ├── main.dart
    │   └── src/
    │       ├── pages/
    │       ├── widgets/
    │       ├── theme/
    │       └── services/
    └── pubspec.yaml
```

## API Endpoints

### Player Endpoints
- `GET /player/stats?accountId=<id>` - Get player stats
- `GET /player/search?query=<query>` - Search players

### Hero Endpoints
- `GET /hero/all` - Get all heroes
- `GET /hero/all?limit=<n>` - Get a limited hero list
- `GET /hero/<id>` - Get hero by ID
- `POST /hero/refresh` - Force fresh upstream data and return a fetch timestamp

### Hero data contract

`GET /hero/all` returns `{ "heroes": [...], "refreshedAt": "..." }`. Each hero includes actual `wins`, `losses`, `matchesPlayed`, `winRate`, `pickRate`, `banRate`, `tier`, and `tierScore`.

Tiers use a documented 1,000-match, 50% prior for small-sample smoothing:

```text
score = (wins + 500) / (wins + losses + 1000) * 100
```

S+ ≥ 54, S ≥ 52, A ≥ 50, B ≥ 47, C below 47. Observed win rate remains exactly `wins / (wins + losses) * 100`; smoothing affects only tier assignment. Voting and manual/admin tier overrides are removed.

### Build Endpoints
- `GET /build/all` - Get all builds
- `GET /build/featured?limit=<n>` - Get featured builds
- `GET /build/<id>` - Get build by ID

### Stats Endpoints
- `GET /stats/global` - Get global stats
- `GET /stats/leaderboard` - Get leaderboard

## Environment Variables

Server environment:
```sh
PORT=8080
DEADLOCK_API_URL=https://api.deadlock-api.com
DEADLOCK_ASSETS_API_URL=https://api.deadlock-api.com
PAUSELOCK_DATA_DIR=/opt/pauselock/data
PAUSELOCK_ENV=production
PAUSELOCK_ALLOWED_ORIGINS=https://pauselock.pro
PAUSELOCK_TRUST_PROXY=true
```

`PAUSELOCK_ALLOWED_ORIGINS` is a comma-separated origin allowlist. Production defaults to `https://pauselock.pro`; localhost development is enabled only when `PAUSELOCK_ENV` is not `production`. Set `PAUSELOCK_TRUST_PROXY=true` only when the API is exclusively reachable through a trusted proxy that overwrites `X-Forwarded-For`.

On Windows, storage defaults to `%LOCALAPPDATA%\Pauselock`. A process lock prevents a second API process from sharing the same data directory. No default administrator is created. To bootstrap the first administrator on an empty user store, configure `PAUSELOCK_ADMIN_PASSWORD` with a generated password of at least 12 characters and optionally `PAUSELOCK_ADMIN_USERNAME` and `PAUSELOCK_ADMIN_EMAIL`.

**Before deploying account/security changes, follow [DEPLOYMENT.md](DEPLOYMENT.md).** It covers default-credential auditing, session invalidation, data backups, bootstrap recovery, and post-deployment verification.

See [TODO.md](TODO.md) for the prioritized implementation roadmap.

## Verification

```sh
cd pauselock-server
dart analyze
dart test

cd ../pauselock-app
flutter test
flutter build web --release
```

The current SDK reports informational Material-import deprecation notices during `flutter analyze`. These are tracked in the roadmap and do not prevent the web build.

A direct upstream smoke check using the supported `v1/assets/heroes` endpoint returned 44 live heroes with real win/loss analytics. Local test fixtures use mocks so tests remain deterministic; production requests do not use fixtures or demo data.

## VPS deployment and development

All development now happens on the VPS. Use the `testing` branch for development
and `main` for the public production site. The two environments have separate
services, web builds, account stores, and announcements.

- Production: https://pauselock.pro — `/opt/pauselock/production`
- Testing: https://testing.pauselock.pro — `/opt/pauselock/testing`

See [deploy/README.md](deploy/README.md) for the VPS workflow, operations, and
rollback instructions.

## License

MIT License

## Disclaimer

This is an unofficial fan-made project. Deadlock is a trademark of Valve Corporation.
