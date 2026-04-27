#!/usr/bin/env bash
# =============================================================================
#  Cortex Core — interactive installer
#
#  Walks you through .env configuration, creates required directories,
#  and starts the docker stack. Run as root or with sudo.
# =============================================================================

set -euo pipefail

# ----- helpers --------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
ENV_EXAMPLE="$SCRIPT_DIR/.env.example"

c_red()    { printf "\033[31m%s\033[0m" "$1"; }
c_green()  { printf "\033[32m%s\033[0m" "$1"; }
c_yellow() { printf "\033[33m%s\033[0m" "$1"; }
c_cyan()   { printf "\033[36m%s\033[0m" "$1"; }
c_bold()   { printf "\033[1m%s\033[0m" "$1"; }

banner() {
  cat <<'BANNER'

   ___          _              ___
  / __\___  _ _| |_ _____  __ / __\___  _ __ ___
 / /  / _ \| '__| __/ _ \ \/ // /  / _ \| '__/ _ \
/ /__| (_) | |  | ||  __/>  </ /__| (_) | | |  __/
\____/\___/|_|   \__\___/_/\_\____/\___/|_|  \___|

  Self-hosted media stack with VPN, 2FA and reverse proxy
  https://github.com/pdegidio/cortex-core

BANNER
}

prompt() {
  local var="$1" question="$2" default="${3:-}"
  local prompt_text answer
  if [[ -n "$default" ]]; then
    prompt_text="$question [$default]: "
  else
    prompt_text="$question: "
  fi
  read -r -p "$prompt_text" answer
  if [[ -z "$answer" && -n "$default" ]]; then
    answer="$default"
  fi
  printf -v "$var" '%s' "$answer"
}

prompt_secret() {
  local var="$1" question="$2"
  local answer
  read -r -s -p "$question: " answer
  echo
  printf -v "$var" '%s' "$answer"
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    c_red "ERROR"; echo ": '$1' is required but not installed."
    case "$1" in
      docker) echo "  Install Docker: https://docs.docker.com/engine/install/" ;;
    esac
    exit 1
  fi
}

# ----- preflight ------------------------------------------------------------
banner

require_cmd docker

if ! docker compose version >/dev/null 2>&1; then
  c_red "ERROR"; echo ": Docker Compose v2 plugin required (try 'docker compose version')."
  exit 1
fi

if [[ "$EUID" -ne 0 ]]; then
  c_yellow "Note"; echo ": running as non-root. Will use 'sudo' for system commands."
  SUDO="sudo"
else
  SUDO=""
fi

# ----- check existing .env --------------------------------------------------
if [[ -f "$ENV_FILE" ]]; then
  c_yellow "Found existing .env file."; echo
  read -r -p "Overwrite it? (y/N): " overwrite
  if [[ "${overwrite,,}" != "y" ]]; then
    c_cyan "Skipping configuration. Will use existing .env."; echo
    SKIP_CONFIG=1
  else
    cp "$ENV_FILE" "$ENV_FILE.bak.$(date +%Y%m%d_%H%M%S)"
    c_green "Backed up existing .env"; echo
    SKIP_CONFIG=0
  fi
else
  SKIP_CONFIG=0
fi

# ----- interactive config ---------------------------------------------------
if [[ "$SKIP_CONFIG" -eq 0 ]]; then
  echo
  c_bold "Step 1/5 — Filesystem layout"; echo
  echo "Cortex needs three directories:"
  echo "  CONFIG_DIR    where service configurations are stored"
  echo "  MEDIA_DIR     your media library (Plex, Sonarr, Radarr point here)"
  echo "  DOWNLOADS_DIR where qBittorrent puts torrents (must share filesystem with MEDIA_DIR for hardlinks)"
  echo
  prompt CONFIG_DIR    "Config directory"    "$SCRIPT_DIR/config"
  prompt MEDIA_DIR     "Media directory"     "/srv/media"
  prompt DOWNLOADS_DIR "Downloads directory" "/srv/downloads"

  echo
  c_bold "Step 2/5 — User and timezone"; echo
  DEFAULT_PUID=$(id -u "${SUDO_USER:-$USER}" 2>/dev/null || echo 1000)
  DEFAULT_PGID=$(id -g "${SUDO_USER:-$USER}" 2>/dev/null || echo 1000)
  DEFAULT_TZ=$(timedatectl 2>/dev/null | awk -F': ' '/Time zone/ {print $2}' | awk '{print $1}')
  DEFAULT_TZ="${DEFAULT_TZ:-Europe/Rome}"
  prompt PUID "User ID (PUID)"    "$DEFAULT_PUID"
  prompt PGID "Group ID (PGID)"   "$DEFAULT_PGID"
  prompt TZ   "Timezone"          "$DEFAULT_TZ"

  echo
  c_bold "Step 3/5 — VPN (Gluetun) for qBittorrent"; echo
  echo "qBittorrent will be tunneled through Gluetun. If gluetun is down, qBit has no network."
  echo
  echo "Common providers (lowercase, exact spelling matters):"
  echo "  mullvad, protonvpn, private internet access, nordvpn, airvpn, surfshark, expressvpn"
  echo
  prompt VPN_PROVIDER "VPN provider" "private internet access"
  echo
  echo "VPN type:"
  echo "  wireguard  — Mullvad, ProtonVPN, AirVPN (faster, recommended)"
  echo "  openvpn    — PIA, ExpressVPN, most NordVPN setups"
  prompt VPN_TYPE "VPN type (wireguard/openvpn)" "openvpn"

  WIREGUARD_PRIVATE_KEY=""
  WIREGUARD_ADDRESSES=""
  OPENVPN_USER=""
  OPENVPN_PASSWORD=""
  VPN_COUNTRIES=""
  VPN_REGIONS=""
  VPN_CITIES=""
  VPN_PORT_FORWARDING="off"
  VPN_PORT_FORWARDING_PROVIDER=""

  case "${VPN_TYPE,,}" in
    wireguard)
      echo
      c_yellow "WireGuard credentials needed (paste from your provider's dashboard)"; echo
      echo "  Mullvad: https://mullvad.net/en/account/wireguard-config"
      echo "  ProtonVPN: https://account.proton.me/u/0/vpn/WireGuard"
      prompt_secret WIREGUARD_PRIVATE_KEY "  WireGuard private key"
      prompt        WIREGUARD_ADDRESSES   "  WireGuard address (e.g. 10.64.0.2/32)" "10.64.0.2/32"
      prompt        VPN_COUNTRIES         "  Country (or comma-separated list)" "Switzerland"
      ;;
    openvpn)
      echo
      c_yellow "OpenVPN credentials needed (your VPN account login)"; echo
      echo "  PIA: same email/password you use to log into the PIA dashboard."
      prompt        OPENVPN_USER     "  OpenVPN username (often your account email)"
      prompt_secret OPENVPN_PASSWORD "  OpenVPN password"
      echo
      if [[ "${VPN_PROVIDER,,}" == "private internet access" ]]; then
        prompt VPN_REGIONS "  Region (PIA naming, e.g. Switzerland, Netherlands, US East)" "Switzerland"
        echo
        c_cyan "PIA supports port forwarding — recommended for incoming torrent connections."; echo
        read -r -p "  Enable port forwarding? (Y/n): " pf_answer
        if [[ "${pf_answer,,}" != "n" ]]; then
          VPN_PORT_FORWARDING="on"
          VPN_PORT_FORWARDING_PROVIDER="private internet access"
        fi
      else
        prompt VPN_COUNTRIES "  Country (or comma-separated list)" ""
      fi
      ;;
    *)
      c_red "Unknown VPN_TYPE: $VPN_TYPE. Falling back to wireguard."; echo
      VPN_TYPE="wireguard"
      prompt_secret WIREGUARD_PRIVATE_KEY "  WireGuard private key"
      prompt        WIREGUARD_ADDRESSES   "  WireGuard address (e.g. 10.64.0.2/32)" "10.64.0.2/32"
      prompt        VPN_COUNTRIES         "  Country" "Switzerland"
      ;;
  esac

  echo
  c_bold "Step 4/5 — qBittorrent and ntfy"; echo
  prompt QBITTORRENT_PORT "qBittorrent web UI port" "8111"
  prompt TORRENT_PORT     "Torrent listening port"  "6881"
  prompt NTFY_TOPIC       "ntfy topic name"         "homelab-system"

  echo
  c_bold "Step 5/5 — Plex"; echo
  echo "Plex claim token is needed only on FIRST run to associate this server"
  echo "with your Plex account. Get one (valid 4 min) at: https://plex.tv/claim"
  prompt PLEX_CLAIM "Plex claim token (leave empty if not first run)" ""

  # ----- write .env -------------------------------------------------------
  cp "$ENV_EXAMPLE" "$ENV_FILE"

  set_kv() {
    local key="$1" value="$2"
    local escaped="${value//\//\\/}"
    escaped="${escaped//&/\\&}"
    sed -i.bak -E "s|^${key}=.*|${key}=${escaped}|" "$ENV_FILE"
  }

  set_kv CONFIG_DIR                    "$CONFIG_DIR"
  set_kv MEDIA_DIR                     "$MEDIA_DIR"
  set_kv DOWNLOADS_DIR                 "$DOWNLOADS_DIR"
  set_kv PUID                          "$PUID"
  set_kv PGID                          "$PGID"
  set_kv TZ                            "$TZ"
  set_kv VPN_PROVIDER                  "$VPN_PROVIDER"
  set_kv VPN_TYPE                      "$VPN_TYPE"
  set_kv VPN_COUNTRIES                 "$VPN_COUNTRIES"
  set_kv VPN_REGIONS                   "$VPN_REGIONS"
  set_kv VPN_CITIES                    "$VPN_CITIES"
  set_kv WIREGUARD_PRIVATE_KEY         "$WIREGUARD_PRIVATE_KEY"
  set_kv WIREGUARD_ADDRESSES           "$WIREGUARD_ADDRESSES"
  set_kv OPENVPN_USER                  "$OPENVPN_USER"
  set_kv OPENVPN_PASSWORD              "$OPENVPN_PASSWORD"
  set_kv VPN_PORT_FORWARDING           "$VPN_PORT_FORWARDING"
  set_kv VPN_PORT_FORWARDING_PROVIDER  "$VPN_PORT_FORWARDING_PROVIDER"
  set_kv QBITTORRENT_PORT              "$QBITTORRENT_PORT"
  set_kv TORRENT_PORT                  "$TORRENT_PORT"
  set_kv NTFY_TOPIC                    "$NTFY_TOPIC"
  set_kv PLEX_CLAIM                    "$PLEX_CLAIM"
  rm -f "$ENV_FILE.bak"

  c_green ".env written: $ENV_FILE"; echo
fi

# ----- create directories ---------------------------------------------------
echo
c_bold "Creating directories"; echo
# shellcheck source=/dev/null
source "$ENV_FILE"

for dir in \
  "$CONFIG_DIR/sonarr" \
  "$CONFIG_DIR/radarr" \
  "$CONFIG_DIR/prowlarr" \
  "$CONFIG_DIR/qbittorrent" \
  "$CONFIG_DIR/gluetun" \
  "$CONFIG_DIR/plex" \
  "$CONFIG_DIR/tautulli" \
  "$CONFIG_DIR/authelia" \
  "$CONFIG_DIR/nginx-proxy-manager/data" \
  "$CONFIG_DIR/nginx-proxy-manager/letsencrypt" \
  "$CONFIG_DIR/ntfy/cache" \
  "$CONFIG_DIR/ntfy/data" \
  "$CONFIG_DIR/uptime-kuma" \
  "$CONFIG_DIR/crowdsec/conf" \
  "$CONFIG_DIR/crowdsec/data" \
  "$MEDIA_DIR/TVSeries" \
  "$MEDIA_DIR/Movies" \
  "$DOWNLOADS_DIR"
do
  $SUDO mkdir -p "$dir"
done

$SUDO chown -R "$PUID:$PGID" "$CONFIG_DIR"
c_green "Directories created and chowned to $PUID:$PGID"; echo

# ----- start the stack ------------------------------------------------------
echo
c_bold "Starting docker stack"; echo
cd "$SCRIPT_DIR"
$SUDO docker compose pull
$SUDO docker compose up -d

echo
c_green "Cortex Core is starting up."; echo
echo
echo "Service URLs (replace HOST_IP with your server's IP):"
echo "  NGINX Proxy Manager admin    http://HOST_IP:81"
echo "    default login:             admin@example.com / changeme  <- CHANGE NOW"
echo "  Sonarr                       http://HOST_IP:8989"
echo "  Radarr                       http://HOST_IP:7878"
echo "  Prowlarr                     http://HOST_IP:9696"
echo "  qBittorrent                  http://HOST_IP:${QBITTORRENT_PORT:-8111}"
echo "    initial login: docker logs qbittorrent | grep 'temporary password'"
echo "  Plex                         http://HOST_IP:32400/web"
echo "  Tautulli                     http://HOST_IP:8181"
echo "  Authelia                     http://HOST_IP:9091  (configure /config/configuration.yml first)"
echo "  ntfy                         http://HOST_IP:${NTFY_PORT:-8090}"
echo "  Uptime Kuma                  http://HOST_IP:3001"
echo
echo "Next steps:"
echo "  1. Read README.md  ->  'After install — first 30 minutes'"
echo "  2. Read docs/troubleshooting.md for the 30+ gotchas"
echo "  4. Verify VPN works:  docker exec gluetun wget -qO- https://ipinfo.io/ip"
echo "                        (should NOT match your real IP)"
echo
c_cyan "Done."; echo
