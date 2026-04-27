# Changelog

All notable changes to Cortex Core will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [1.0.0] — 2026-04-27

Initial release.

### Added

**Stack composition (`docker-compose.yml`)**
- Sonarr, Radarr, Prowlarr, Flaresolverr — *arr suite with cross-network connectivity
- qBittorrent + Gluetun — torrent client tunneled through VPN via `network_mode: service:gluetun`
- Plex (host network) + Tautulli — media server and statistics
- NGINX Proxy Manager + Authelia — reverse proxy with optional 2FA forward-auth
- ntfy — self-hosted push notifications
- Uptime Kuma — uptime monitor
- CrowdSec — community firewall reading NPM access logs
- Watchtower — Docker image update notifications (monitor-only by default)

**Two networks**
- `cortex_frontend` — services exposed via NPM
- `cortex_backend` — internal service-to-service communication

**Interactive installer (`install.sh`)**
- Detects Docker + Docker Compose v2
- 5-step wizard: filesystem layout, user/timezone, VPN credentials, qBittorrent and ntfy ports, Plex claim token
- Reads system defaults from `id`, `timedatectl`
- Backs up existing `.env` before overwriting
- Creates all required directories with correct ownership
- Pulls images and brings the stack up
- Prints service URLs and next steps

**Documentation**
- `README.md` (English) and `README.it.md` (Italian) — quick start, architecture, after-install steps
- `docs/troubleshooting.md` — 30+ documented gotchas with fixes
- `docs/authelia-setup.md` — Authelia + NPM forward-auth walkthrough
- `docs/authelia-configuration.yml.example` — working Authelia config template
- `docs/npm-proxy-config.md` — NGINX Proxy Manager configuration tips for *arr services

### Configuration via `.env`

- `CONFIG_DIR`, `MEDIA_DIR`, `DOWNLOADS_DIR` — filesystem paths
- `PUID`, `PGID`, `TZ` — user, group, timezone
- `VPN_PROVIDER`, `VPN_TYPE`, `VPN_COUNTRIES` — Gluetun configuration
- `WIREGUARD_PRIVATE_KEY`, `WIREGUARD_ADDRESSES` — VPN credentials
- `QBITTORRENT_PORT`, `TORRENT_PORT` — qBittorrent ports
- `NTFY_URL`, `NTFY_TOPIC`, `NTFY_PORT` — ntfy configuration
- `PLEX_CLAIM` — first-time Plex association
- `WATCHTOWER_MONITOR_ONLY`, `WATCHTOWER_SCHEDULE` — auto-update behavior

### Tested with

- Debian 12.5
- Docker 26.1, Compose v2.27
- Mullvad WireGuard, ProtonVPN WireGuard
- Plex Pass and free tier
- Linuxserver.io image set as of April 2026
