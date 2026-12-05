#!/usr/bin/env bash
# CYBEROOT hardened deployment of reNgine-ng on a dedicated Ubuntu/Debian host.
#
# Run with sudo from a regular user whose UID is 1000 (required for the prebuilt images):
#   sudo ./cyberoot/deploy.sh --domain scan.example.com --admin-cidr 203.0.113.10/32
#   sudo ./cyberoot/deploy.sh --domain scan.internal --bind-ip 100.64.0.5      # VPN only
set -euo pipefail

DOMAIN=""
ADMIN_CIDR=""
BIND_IP="0.0.0.0"
ADMIN_EMAIL="admin@localhost"
ADMIN_USER="cyberoot-admin"
INSTALL_TYPE="prebuilt"

usage() { sed -n '2,7p' "$0"; echo "Options: --domain --admin-cidr --bind-ip --admin-email --admin-user --from-source"; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --domain) DOMAIN="$2"; shift 2 ;;
    --admin-cidr) ADMIN_CIDR="$2"; shift 2 ;;
    --bind-ip) BIND_IP="$2"; shift 2 ;;
    --admin-email) ADMIN_EMAIL="$2"; shift 2 ;;
    --admin-user) ADMIN_USER="$2"; shift 2 ;;
    --from-source) INSTALL_TYPE="source"; shift ;;
    -h|--help) usage ;;
    *) echo "Unknown option: $1"; usage ;;
  esac
done

[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
[[ -n "$DOMAIN" ]] || { echo "--domain is required."; usage; }
if [[ -z "$ADMIN_CIDR" && "$BIND_IP" == "0.0.0.0" ]]; then
  echo "Refusing to expose the UI to the whole internet."
  echo "Pass --admin-cidr <office or VPN IP>/32 and/or --bind-ip <VPN interface IP>."
  exit 1
fi
if [[ -z "${SUDO_USER:-}" || "$(id -u "${SUDO_USER:-root}")" -ne 1000 ]]; then
  echo "Warning: prebuilt images need the installing user to have UID 1000."
  echo "reNgine-ng will build the images from source instead (30-60 minutes)."
  INSTALL_TYPE="source"
fi

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_DIR"

echo "[1/6] Installing prerequisites"
apt-get update -y
apt-get install -y ca-certificates curl make openssl iptables
command -v docker >/dev/null 2>&1 || apt-get install -y docker.io
docker compose version >/dev/null 2>&1 || apt-get install -y docker-compose-v2 || apt-get install -y docker-compose-plugin
systemctl enable --now docker

echo "[2/6] Writing .env with unique secrets"
if [[ -f .env ]]; then
  cp .env ".env.bak.$(date +%s)"
else
  cp .env-dist .env
fi
rand() { openssl rand -base64 64 | tr -dc 'A-Za-z0-9' | head -c "$1"; }
setenv() {
  if grep -q "^$1=" .env; then sed -i "s|^$1=.*|$1=$2|" .env; else echo "$1=$2" >> .env; fi
}
getenv() { grep "^$1=" .env | cut -d= -f2- || true; }
# Keep existing secrets on re-runs so the database stays readable
[[ -n "$(getenv POSTGRES_PASSWORD)" ]] || setenv POSTGRES_PASSWORD "$(rand 32)"
[[ -n "$(getenv AUTHORITY_PASSWORD)" ]] || setenv AUTHORITY_PASSWORD "$(rand 32)"
NEW_ADMIN=false
if [[ -z "$(getenv DJANGO_SUPERUSER_PASSWORD)" ]]; then
  setenv DJANGO_SUPERUSER_PASSWORD "$(rand 24)"; NEW_ADMIN=true
fi
setenv DOMAIN_NAME "$DOMAIN"
setenv COMPANY "CYBEROOT"
setenv AUTHORITY_NAME "CYBEROOT-reNgine-CA"
setenv DJANGO_SUPERUSER_USERNAME "$ADMIN_USER"
setenv DJANGO_SUPERUSER_EMAIL "$ADMIN_EMAIL"
setenv RENGINE_BIND_IP "$BIND_IP"
setenv INSTALL_TYPE "$INSTALL_TYPE"
chmod 600 .env
[[ -n "${SUDO_USER:-}" ]] && chown "$SUDO_USER" .env

if $NEW_ADMIN; then
  CRED_FILE=/root/rengine-credentials.txt
  ( umask 077; cat > "$CRED_FILE" <<CREDS
reNgine-ng (CYBEROOT) - generated $(date -u +%FT%TZ)
URL:            https://$DOMAIN
Admin user:     $ADMIN_USER
Admin password: $(getenv DJANGO_SUPERUSER_PASSWORD)
Change this password after first login, store it in the company vault, then delete this file.
CREDS
  )
fi

echo "[3/6] Restricting UI access (Docker bypasses ufw, so rules go in DOCKER-USER)"
if [[ -n "$ADMIN_CIDR" ]]; then
  EXT_IF="$(ip route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -1)"
  iptables -N DOCKER-USER 2>/dev/null || true
  # Inserted in reverse order. Final order: ESTABLISHED -> allowlist -> drop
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

echo "[4/6] Installing reNgine-ng ($INSTALL_TYPE) - this can take a while"
./install.sh -n

echo "[5/6] Scheduling daily backup (02:30) and nuclei template update (04:15)"
install -m 700 "$REPO_DIR/cyberoot/backup.sh" /usr/local/sbin/rengine-backup
install -m 700 "$REPO_DIR/cyberoot/update-templates.sh" /usr/local/sbin/rengine-update-templates
cat > /etc/cron.d/rengine-cyberoot <<CRON
30 2 * * * root REPO_DIR=$REPO_DIR /usr/local/sbin/rengine-backup >> /var/log/rengine-backup.log 2>&1
15 4 * * * root /usr/local/sbin/rengine-update-templates >> /var/log/rengine-templates.log 2>&1
CRON

echo "[6/6] Enabling automatic OS security updates"
DEBIAN_FRONTEND=noninteractive apt-get install -y unattended-upgrades
dpkg-reconfigure -f noninteractive unattended-upgrades

echo
echo "Done. Open https://$DOMAIN from an allowed address."
$NEW_ADMIN && echo "Initial credentials: /root/rengine-credentials.txt (root only)."
