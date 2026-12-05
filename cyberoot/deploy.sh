#!/usr/bin/env bash
# CYBEROOT hardened deployment of reNgine on a dedicated Ubuntu/Debian host.
# Usage:
#   sudo ./cyberoot/deploy.sh --domain scan.example.com --admin-cidr 203.0.113.10/32 [--bind-ip 100.64.0.5] [--admin-email you@example.com]
set -euo pipefail

DOMAIN=""
ADMIN_CIDR=""
BIND_IP="0.0.0.0"
ADMIN_EMAIL="admin@localhost"
ADMIN_USER="cyberoot-admin"

usage() { sed -n '2,5p' "$0"; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --domain) DOMAIN="$2"; shift 2 ;;
    --admin-cidr) ADMIN_CIDR="$2"; shift 2 ;;
    --bind-ip) BIND_IP="$2"; shift 2 ;;
    --admin-email) ADMIN_EMAIL="$2"; shift 2 ;;
    --admin-user) ADMIN_USER="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "Unknown option: $1"; usage ;;
  esac
done

[[ $EUID -eq 0 ]] || { echo "Run as root (sudo)."; exit 1; }
[[ -n "$DOMAIN" ]] || { echo "--domain is required."; usage; }
if [[ -z "$ADMIN_CIDR" && "$BIND_IP" == "0.0.0.0" ]]; then
  echo "Refusing to expose the UI to the whole internet."
  echo "Pass --admin-cidr <office/VPN IP>/32 and/or --bind-ip <VPN interface IP>."
  exit 1
fi

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_DIR"

echo "[1/6] Installing prerequisites"
apt-get update -y
apt-get install -y ca-certificates curl make openssl iptables
if ! command -v docker >/dev/null 2>&1; then
  apt-get install -y docker.io
fi
if ! docker compose version >/dev/null 2>&1; then
  apt-get install -y docker-compose-v2 || apt-get install -y docker-compose-plugin
fi
systemctl enable --now docker

echo "[2/6] Generating unique secrets (replacing the public defaults shipped in .env)"
[[ -f .env.upstream ]] || cp .env .env.upstream
rand() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c "$1"; }
PG_PASS="$(rand 32)"
SU_PASS="$(rand 24)"
CA_PASS="$(rand 32)"
setenv() {
  if grep -q "^$1=" .env; then sed -i "s|^$1=.*|$1=$2|" .env; else echo "$1=$2" >> .env; fi
}
setenv DOMAIN_NAME "$DOMAIN"
setenv COMPANY "CYBEROOT"
setenv AUTHORITY_NAME "CYBEROOT-reNgine-CA"
setenv AUTHORITY_PASSWORD "$CA_PASS"
setenv POSTGRES_PASSWORD "$PG_PASS"
setenv DJANGO_SUPERUSER_USERNAME "$ADMIN_USER"
setenv DJANGO_SUPERUSER_EMAIL "$ADMIN_EMAIL"
setenv DJANGO_SUPERUSER_PASSWORD "$SU_PASS"
setenv RENGINE_BIND_IP "$BIND_IP"
chmod 600 .env
git update-index --assume-unchanged .env 2>/dev/null || true

CRED_FILE=/root/rengine-credentials.txt
umask 077
cat > "$CRED_FILE" <<CREDS
reNgine (CYBEROOT) - generated $(date -u +%FT%TZ)
URL:            https://$DOMAIN
Admin user:     $ADMIN_USER
Admin password: $SU_PASS
Change this password after first login and store it in the company vault. Then delete this file.
CREDS

echo "[3/6] Restricting UI access (Docker bypasses ufw, so rules go in DOCKER-USER)"
if [[ -n "$ADMIN_CIDR" ]]; then
  EXT_IF="$(ip route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -1)"
  iptables -N DOCKER-USER 2>/dev/null || true
  # Insert in reverse order: final order is ESTABLISHED -> allowlist -> drop
  iptables -C DOCKER-USER -i "$EXT_IF" -p tcp -m multiport --dports 443,8082 -j DROP 2>/dev/null \
    || iptables -I DOCKER-USER -i "$EXT_IF" -p tcp -m multiport --dports 443,8082 -j DROP
  IFS=',' read -ra CIDRS <<< "$ADMIN_CIDR"
  for c in "${CIDRS[@]}"; do
    iptables -C DOCKER-USER -i "$EXT_IF" -s "$c" -p tcp -m multiport --dports 443,8082 -j RETURN 2>/dev/null \
      || iptables -I DOCKER-USER -i "$EXT_IF" -s "$c" -p tcp -m multiport --dports 443,8082 -j RETURN
  done
  iptables -C DOCKER-USER -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN 2>/dev/null \
    || iptables -I DOCKER-USER -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
  DEBIAN_FRONTEND=noninteractive apt-get install -y iptables-persistent
  netfilter-persistent save
fi

echo "[4/6] Generating TLS certificates"
make certs

echo "[5/6] Building and starting reNgine (this takes 20-40 minutes on first run)"
make build
make up
echo "Waiting for the web container to become ready..."
for i in $(seq 1 60); do
  if docker compose exec -T web python3 manage.py check >/dev/null 2>&1; then break; fi
  sleep 10
done
make migrate
make username isNonInteractive=true || echo "Superuser may already exist - skipping."

echo "[6/6] Installing daily database backup (02:30, 30 day retention)"
install -m 700 "$REPO_DIR/cyberoot/backup.sh" /usr/local/sbin/rengine-backup
echo "30 2 * * * root REPO_DIR=$REPO_DIR /usr/local/sbin/rengine-backup >> /var/log/rengine-backup.log 2>&1" > /etc/cron.d/rengine-backup

echo
echo "Done. Open https://$DOMAIN from an allowed address."
echo "Initial credentials: $CRED_FILE (root only)."
