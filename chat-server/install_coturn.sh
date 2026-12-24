#!/usr/bin/env bash
set -euo pipefail

# نصب سبک و امن coturn روی VPS (رم مصرفی ~۱۵MB، بدون Open Relay)
# فقط وقتی اتصال مستقیم P2P (STUN) روی اینترنت موبایل 4G/5G برقرار نشود استفاده می‌شود.

REALM="shajare.payeshschool.ir"
ENV_FILE="/opt/chat-server/.env"
EXTERNAL_IP="${1:-85.133.145.228}"

apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y coturn openssl

# تولید رمز امن HMAC (یا استفاده از مقدار قبلی اگر قبلاً تنظیم شده)
TURN_SECRET="$(grep -E '^TURN_SECRET=' "$ENV_FILE" | cut -d= -f2- || true)"
if [ -z "$TURN_SECRET" ]; then
  TURN_SECRET="$(openssl rand -hex 24)"
fi

cat > /etc/turnserver.conf <<EOF
listening-port=3478
fingerprint
use-auth-secret
static-auth-secret=${TURN_SECRET}
realm=${REALM}
external-ip=${EXTERNAL_IP}
min-port=49152
max-port=49352
total-quota=100
user-quota=10
max-bps=1500000
stale-nonce=600
no-loopback-peers
no-multicast-peers
no-cli
no-tlsv1
no-tlsv1_1
log-file=/var/log/turnserver.log
simple-log
EOF

# فعال‌سازی سرویس
sed -i 's/#TURNSERVER_ENABLED=1/TURNSERVER_ENABLED=1/' /etc/default/coturn || true
systemctl enable coturn
systemctl restart coturn

# افزودن متغیرها به .env سرور چت (بدون چاپ رمز)
grep -q '^TURN_HOST=' "$ENV_FILE" && sed -i "s|^TURN_HOST=.*|TURN_HOST=${REALM}|" "$ENV_FILE" || echo "TURN_HOST=${REALM}" >> "$ENV_FILE"
grep -q '^TURN_PORT=' "$ENV_FILE" && sed -i "s|^TURN_PORT=.*|TURN_PORT=3478|" "$ENV_FILE" || echo "TURN_PORT=3478" >> "$ENV_FILE"
grep -q '^TURN_SECRET=' "$ENV_FILE" && sed -i "s|^TURN_SECRET=.*|TURN_SECRET=${TURN_SECRET}|" "$ENV_FILE" || echo "TURN_SECRET=${TURN_SECRET}" >> "$ENV_FILE"

cd /opt/chat-server && docker compose up -d chat
echo "COTURN_READY"
systemctl is-active coturn
free -m | head -n 2
