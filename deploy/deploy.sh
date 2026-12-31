#!/usr/bin/env bash
# Build and activate one isolated Pauselock VPS environment.
set -euo pipefail

readonly environment="${1:-}"
case "$environment" in
  production)
    branch=main
    domain=pauselock.pro
    port=8080
    ;;
  testing)
    branch=testing
    domain=testing.pauselock.pro
    port=8081
    ;;
  *)
    echo "Usage: ./deploy/deploy.sh production|testing" >&2
    exit 2
    ;;
esac

source_dir="/opt/pauselock/$environment"
service="pauselock-api-$environment"
release="release-$(date -u +%Y%m%dT%H%M%SZ)-$$"
backup="/opt/pauselock/backups/$release/$environment"
export PATH=/opt/flutter/bin:$PATH

cd "$source_dir"
test "$(git branch --show-current)" = "$branch"
test -z "$(git status --porcelain)"
git fetch origin "$branch"
test "$(git rev-parse HEAD)" = "$(git rev-parse "origin/$branch")"

mkdir -p "$backup"
(
  cd pauselock-server
  dart pub get
  dart analyze lib test
  dart test
  dart compile exe bin/server.dart -o "$source_dir/pauselock_server.next"
)
(
  cd pauselock-app
  flutter pub get
  flutter test
  flutter analyze --no-fatal-infos
  # Flutter's service worker can retain a previous release's compiled assets.
  # This deployment is an online web app, not an offline PWA.
  flutter build web --release --pwa-strategy=none
)
cp -a pauselock-app/build/web "$backup/web"
if [[ -d /var/www/pauselock/$environment ]]; then
  rm -rf "$backup/web"
  cp -a "/var/www/pauselock/$environment" "$backup/web"
fi
if [[ -f /opt/pauselock/api-$environment ]]; then
  cp -a "/opt/pauselock/api-$environment" "$backup/api"
fi

sudo install -o "pauselock-$environment" -g "pauselock-$environment" -m 0755 \
  "$source_dir/pauselock_server.next" "/opt/pauselock/api-$environment.next"
sudo mv "/opt/pauselock/api-$environment.next" "/opt/pauselock/api-$environment"
sudo systemctl restart "$service"
for attempt in {1..30}; do
  if curl --fail --silent --show-error --max-time 5 \
      "http://127.0.0.1:$port/health" >/dev/null; then
    break
  fi
  if [[ "$attempt" == 30 ]]; then
    sudo journalctl -u "$service" -n 50 --no-pager
    exit 1
  fi
  sleep 1
done

sudo rsync -a --delete pauselock-app/build/web/ \
  "/var/www/pauselock/$environment/"
sudo nginx -t
sudo systemctl reload nginx
curl --fail --silent --show-error --max-time 30 \
  "https://$domain/api/health"
echo
echo "Deployed $environment ($branch) to https://$domain"
echo "Backup: $backup"
