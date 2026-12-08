#!/bin/bash
# Hamdy VPN server installer (Ubuntu 22.04 / 24.04)
#
#   Main server (accounts + API + VPN):
#     sudo bash install.sh main "السعودية" SA [your-domain.com]
#
#   Extra VPN server (e.g. Egypt):
#     sudo bash install.sh node MAIN_SERVER_IP
#
set -euo pipefail

ROLE="${1:-}"
DIR=/opt/hmvpn
SRC="$(cd "$(dirname "$0")" && pwd)"
WG_PORT=51820
AGENT_PORT=8443
API_PORT=8000

if [[ $EUID -ne 0 ]]; then echo "شغّل السكربت بصلاحية root (sudo)"; exit 1; fi
if [[ "$ROLE" != "main" && "$ROLE" != "node" ]]; then
  echo "الاستخدام:"
  echo "  sudo bash install.sh main \"اسم السيرفر\" CC [domain]"
  echo "  sudo bash install.sh node MAIN_SERVER_IP"
  exit 1
fi
if [[ "$ROLE" == "node" && -z "${2:-}" ]]; then echo "اكتب IP السيرفر الرئيسي"; exit 1; fi

echo ">> تثبيت الحزم..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y wireguard iptables python3-venv curl
# ufw conflicts with Oracle's iptables-persistent, so install it only elsewhere
if ! { [[ -f /etc/iptables/rules.v4 ]] && grep -q "REJECT" /etc/iptables/rules.v4; }; then
  apt-get install -y ufw
fi

PUBLIC_IP=$(curl -4 -s --max-time 10 https://api.ipify.org || hostname -I | awk '{print $1}')
NET_IF=$(ip -4 route show default | awk '{print $5; exit}')
echo ">> IP العام: $PUBLIC_IP   كرت الشبكة: $NET_IF"

# ---------- WireGuard ----------
mkdir -p /etc/wireguard "$DIR"
chmod 700 /etc/wireguard
if [[ ! -f /etc/wireguard/server_private.key ]]; then
  wg genkey | tee /etc/wireguard/server_private.key | wg pubkey > /etc/wireguard/server_public.key
  chmod 600 /etc/wireguard/server_private.key
fi
cat > /etc/wireguard/wg0.conf <<EOF
[Interface]
Address = 10.8.0.1/16
ListenPort = $WG_PORT
PrivateKey = $(cat /etc/wireguard/server_private.key)
PostUp = iptables -t nat -A POSTROUTING -s 10.8.0.0/16 -o $NET_IF -j MASQUERADE; iptables -I FORWARD -i wg0 -j ACCEPT; iptables -I FORWARD -o wg0 -j ACCEPT
PostDown = iptables -t nat -D POSTROUTING -s 10.8.0.0/16 -o $NET_IF -j MASQUERADE; iptables -D FORWARD -i wg0 -j ACCEPT; iptables -D FORWARD -o wg0 -j ACCEPT
EOF
chmod 600 /etc/wireguard/wg0.conf

echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/99-hmvpn.conf
sysctl -p /etc/sysctl.d/99-hmvpn.conf
systemctl enable --now wg-quick@wg0
systemctl restart wg-quick@wg0

# ---------- Python app ----------
cp "$SRC"/node_agent.py "$SRC"/api.py "$SRC"/manage.py "$DIR"/
python3 -m venv "$DIR/venv"
"$DIR/venv/bin/pip" install -q --upgrade pip
"$DIR/venv/bin/pip" install -q "fastapi>=0.110" "uvicorn[standard]>=0.29"

if [[ ! -f "$DIR/env" ]]; then
  cat > "$DIR/env" <<EOF
NODE_SECRET=$(head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 40)
PUBLIC_ENDPOINT=$PUBLIC_IP:$WG_PORT
VPN_DNS=1.1.1.1, 8.8.8.8
HMVPN_DB=$DIR/data.db
HMVPN_PEERS=$DIR/peers.json
ALLOW_REGISTER=1
EOF
  chmod 600 "$DIR/env"
fi
source "$DIR/env"

AGENT_HOST=127.0.0.1
[[ "$ROLE" == "node" ]] && AGENT_HOST=0.0.0.0

cat > /etc/systemd/system/hmvpn-agent.service <<EOF
[Unit]
Description=Hamdy VPN node agent
After=network-online.target wg-quick@wg0.service
Requires=wg-quick@wg0.service

[Service]
EnvironmentFile=$DIR/env
WorkingDirectory=$DIR
ExecStart=$DIR/venv/bin/uvicorn node_agent:app --host $AGENT_HOST --port $AGENT_PORT
Restart=always

[Install]
WantedBy=multi-user.target
EOF

# ---------- firewall ----------
# Oracle Cloud Ubuntu images ship iptables REJECT rules (iptables-persistent) and must not use ufw.
ORACLE=0
if [[ -f /etc/iptables/rules.v4 ]] && grep -q "REJECT" /etc/iptables/rules.v4; then ORACLE=1; fi
open_port() {  # open_port PORT PROTO [SOURCE_IP]
  if [[ $ORACLE == 1 ]]; then
    if [[ -n "${3:-}" ]]; then iptables -I INPUT 1 -s "$3" -p "$2" --dport "$1" -j ACCEPT
    else iptables -I INPUT 1 -p "$2" --dport "$1" -j ACCEPT; fi
  else
    if [[ -n "${3:-}" ]]; then ufw allow from "$3" to any port "$1" proto "$2"
    else ufw allow "$1/$2"; fi
  fi
}
fw_enable() {
  if [[ $ORACLE == 1 ]]; then
    iptables -I FORWARD 1 -i wg0 -j ACCEPT
    iptables -I FORWARD 1 -o wg0 -j ACCEPT
    netfilter-persistent save
  else
    ufw --force enable
  fi
}
if [[ $ORACLE == 1 ]]; then
  echo ">> Oracle Cloud detected: using iptables instead of ufw"
  apt-get install -y iptables-persistent netfilter-persistent
else
  sed -i 's/^DEFAULT_FORWARD_POLICY=.*/DEFAULT_FORWARD_POLICY="ACCEPT"/' /etc/default/ufw
  ufw allow 22/tcp
fi
open_port $WG_PORT udp

if [[ "$ROLE" == "node" ]]; then
  MAIN_IP="$2"
  open_port $AGENT_PORT tcp "$MAIN_IP"
  fw_enable
  systemctl daemon-reload
  systemctl enable --now hmvpn-agent
  systemctl restart hmvpn-agent
  echo
  echo "=========================================================="
  echo " تم تجهيز السيرفر الإضافي."
  echo " نفّذ هذا الأمر على السيرفر الرئيسي (غيّر الاسم والدولة):"
  echo
  echo "  hmvpn add-server --name \"مصر\" --country EG --url http://$PUBLIC_IP:$AGENT_PORT --secret $NODE_SECRET"
  echo "=========================================================="
  exit 0
fi

# ---------- main only ----------
SERVER_NAME="${2:-السيرفر الرئيسي}"
COUNTRY="${3:-SA}"
DOMAIN="${4:-}"

cat > /etc/systemd/system/hmvpn-api.service <<EOF
[Unit]
Description=Hamdy VPN API
After=network-online.target

[Service]
EnvironmentFile=$DIR/env
WorkingDirectory=$DIR
ExecStart=$DIR/venv/bin/uvicorn api:app --host 0.0.0.0 --port $API_PORT --proxy-headers
Restart=always

[Install]
WantedBy=multi-user.target
EOF

cat > /usr/local/bin/hmvpn <<EOF
#!/bin/bash
set -a; source $DIR/env; set +a
cd $DIR && exec $DIR/venv/bin/python manage.py "\$@"
EOF
chmod +x /usr/local/bin/hmvpn

if [[ -n "$DOMAIN" ]]; then
  apt-get install -y debian-keyring debian-archive-keyring apt-transport-https gnupg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -y && apt-get install -y caddy
  echo "$DOMAIN {
  reverse_proxy 127.0.0.1:$API_PORT
}" > /etc/caddy/Caddyfile
  systemctl restart caddy
  open_port 80 tcp
  open_port 443 tcp
  sed -i "s/--host 0.0.0.0/--host 127.0.0.1/" /etc/systemd/system/hmvpn-api.service
  API_URL="https://$DOMAIN"
else
  open_port $API_PORT tcp
  API_URL="http://$PUBLIC_IP:$API_PORT"
fi
fw_enable

systemctl daemon-reload
systemctl enable --now hmvpn-agent hmvpn-api
systemctl restart hmvpn-agent hmvpn-api
sleep 2

if ! hmvpn list-servers | grep -q "127.0.0.1:$AGENT_PORT"; then
  hmvpn add-server --name "$SERVER_NAME" --country "$COUNTRY" --url "http://127.0.0.1:$AGENT_PORT" --secret "$NODE_SECRET"
fi

echo
echo "=========================================================="
echo " تم تجهيز السيرفر الرئيسي."
echo " رابط الـ API (ضعه في GitHub كمتغير API_BASE):"
echo "    $API_URL"
echo " فحص:  curl $API_URL/health"
echo " أوامر الإدارة:  hmvpn list-servers | hmvpn list-users"
echo "=========================================================="
