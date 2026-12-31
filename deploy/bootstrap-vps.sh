#!/usr/bin/env bash
# Initial two-environment host setup; no credentials are written to Git.
set -euo pipefail
export PATH=/opt/flutter/bin:$PATH
repo=https://github.com/bradwbu/pauselock.git

for environment in production testing; do
  user="pauselock-$environment"
  if ! id "$user" >/dev/null 2>&1; then
    sudo useradd --system --home "/var/lib/pauselock/$environment" \
      --create-home --shell /usr/sbin/nologin "$user"
  fi
  sudo install -d -o "$user" -g "$user" -m 0700 "/var/lib/pauselock/$environment"
  sudo install -d -o www-data -g www-data -m 0755 "/var/www/pauselock/$environment"
  sudo install -d -o root -g "$user" -m 0750 /etc/pauselock
  if [[ ! -f "/etc/pauselock/$environment.env" ]]; then
    port=8080
    domain=pauselock.pro
    email=admin@pauselock.pro
    if [[ "$environment" == testing ]]; then
      port=8081
      domain=testing.pauselock.pro
      email=admin@testing.pauselock.pro
    fi
    password="$(openssl rand -base64 32 | tr -d '\n')"
    sudo tee "/etc/pauselock/$environment.env" >/dev/null <<EOF
PORT=$port
PAUSELOCK_ENV=production
PAUSELOCK_ALLOWED_ORIGINS=https://$domain
PAUSELOCK_TRUST_PROXY=true
PAUSELOCK_BIND_ADDRESS=127.0.0.1
PAUSELOCK_DATA_DIR=/var/lib/pauselock/$environment
DEADLOCK_API_URL=https://api.deadlock-api.com
DEADLOCK_ASSETS_API_URL=https://api.deadlock-api.com
PAUSELOCK_ADMIN_USERNAME=admin
PAUSELOCK_ADMIN_EMAIL=$email
PAUSELOCK_ADMIN_PASSWORD=$password
EOF
    sudo chown "root:$user" "/etc/pauselock/$environment.env"
    sudo chmod 0640 "/etc/pauselock/$environment.env"
    umask 077
    {
      echo "Environment: $environment"
      echo "Username: admin"
      echo "Email: $email"
      echo "Password: $password"
    } > "/home/admin/pauselock-$environment-admin.txt"
    chown admin:admin "/home/admin/pauselock-$environment-admin.txt"
  fi
done

sudo tee /etc/sudoers.d/pauselock-deploy >/dev/null <<'EOF'
admin ALL=(root) NOPASSWD: /usr/bin/install -o pauselock-production -g pauselock-production -m 0755 /opt/pauselock/production/pauselock_server.next /opt/pauselock/api-production.next
admin ALL=(root) NOPASSWD: /usr/bin/install -o pauselock-testing -g pauselock-testing -m 0755 /opt/pauselock/testing/pauselock_server.next /opt/pauselock/api-testing.next
admin ALL=(root) NOPASSWD: /usr/bin/mv /opt/pauselock/api-production.next /opt/pauselock/api-production
admin ALL=(root) NOPASSWD: /usr/bin/mv /opt/pauselock/api-testing.next /opt/pauselock/api-testing
admin ALL=(root) NOPASSWD: /usr/bin/systemctl restart pauselock-api-production
admin ALL=(root) NOPASSWD: /usr/bin/systemctl restart pauselock-api-testing
admin ALL=(root) NOPASSWD: /usr/bin/rsync -a --delete /opt/pauselock/production/pauselock-app/build/web/ /var/www/pauselock/production/
admin ALL=(root) NOPASSWD: /usr/bin/rsync -a --delete /opt/pauselock/testing/pauselock-app/build/web/ /var/www/pauselock/testing/
admin ALL=(root) NOPASSWD: /usr/sbin/nginx -t
admin ALL=(root) NOPASSWD: /usr/bin/systemctl reload nginx
EOF
sudo chmod 0440 /etc/sudoers.d/pauselock-deploy
sudo visudo -cf /etc/sudoers.d/pauselock-deploy
sudo apt-get install -y rsync

for environment in production testing; do
  branch=main
  [[ "$environment" == testing ]] && branch=testing
  directory="/opt/pauselock/$environment"
  if [[ ! -d "$directory/.git" ]]; then
    git clone --branch "$branch" "$repo" "$directory"
  fi
  git -C "$directory" config core.autocrlf false
  git -C "$directory" checkout "$branch"
  git -C "$directory" pull --ff-only origin "$branch"
  git -C "$directory" status --short
  sudo tee "/etc/systemd/system/pauselock-api-$environment.service" >/dev/null <<EOF
[Unit]
Description=Pauselock API ($environment)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=pauselock-$environment
Group=pauselock-$environment
EnvironmentFile=/etc/pauselock/$environment.env
ExecStart=/opt/pauselock/api-$environment
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/pauselock/$environment
CapabilityBoundingSet=
AmbientCapabilities=
LockPersonality=true
MemoryDenyWriteExecute=true
RestrictSUIDSGID=true
SystemCallArchitectures=native

[Install]
WantedBy=multi-user.target
EOF
  sudo systemctl daemon-reload
  sudo systemctl enable "pauselock-api-$environment"
done

sudo tee /etc/nginx/sites-available/pauselock-production >/dev/null <<'EOF'
server {
    listen 80;
    listen [::]:80;
    server_name pauselock.pro www.pauselock.pro;
    root /var/www/pauselock/production;
    index index.html;

    location /api/ {
        proxy_pass http://127.0.0.1:8080/;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 90s;
    }
    location / { try_files $uri $uri/ /index.html; }
    location = /index.html { add_header Cache-Control "no-cache"; }
    location ~* \.(?:js|css|png|jpg|jpeg|gif|ico|svg|woff2?|ttf)$ {
        add_header Cache-Control "no-cache" always;
        try_files $uri =404;
    }
}
EOF
sudo tee /etc/nginx/sites-available/pauselock-testing >/dev/null <<'EOF'
server {
    listen 80;
    listen [::]:80;
    server_name testing.pauselock.pro;
    root /var/www/pauselock/testing;
    index index.html;

    location /api/ {
        proxy_pass http://127.0.0.1:8081/;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 90s;
    }
    location / { try_files $uri $uri/ /index.html; }
    location = /index.html { add_header Cache-Control "no-cache"; }
    location ~* \.(?:js|css|png|jpg|jpeg|gif|ico|svg|woff2?|ttf)$ {
        add_header Cache-Control "no-cache" always;
        try_files $uri =404;
    }
}
EOF
sudo ln -sfn /etc/nginx/sites-available/pauselock-production /etc/nginx/sites-enabled/pauselock-production
sudo ln -sfn /etc/nginx/sites-available/pauselock-testing /etc/nginx/sites-enabled/pauselock-testing
sudo rm -f /etc/nginx/sites-enabled/default
sudo nginx -t
sudo systemctl reload nginx
bash /opt/pauselock/production/deploy/deploy.sh production
bash /opt/pauselock/testing/deploy/deploy.sh testing
sudo certbot --nginx --non-interactive --agree-tos --register-unsafely-without-email --redirect -d pauselock.pro -d testing.pauselock.pro
sudo nginx -t
sudo systemctl reload nginx
