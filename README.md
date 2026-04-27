# Cortex Core

> A production-ready, self-hosted media stack with VPN, 2FA, and reverse proxy. One docker-compose, one install.sh, one stack that doesn't fall over at 2 AM.

![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)
![Docker Compose v2](https://img.shields.io/badge/Docker_Compose-v2-blue)
![Tested on Debian 12](https://img.shields.io/badge/Tested-Debian_12-orange)

## What is Cortex Core?

Cortex Core is a pre-wired Docker stack for a complete self-hosted media server. It bundles thirteen services that homelabbers normally spend weekends getting to play nicely together — Sonarr, Radarr, Prowlarr, qBittorrent (tunneled through Gluetun VPN), Plex, Tautulli, Flaresolverr, NGINX Proxy Manager, Authelia (2FA), CrowdSec, Uptime Kuma, ntfy, and Watchtower. Configuration paths, network topology, dependency ordering and 30+ real-world gotchas are already solved.

This is not a tutorial. It's a working stack you deploy and use.

## Why this exists

Most "complete homelab" tutorials work for the first 20 minutes, then break in subtle ways: docker subnet exhaustion at 2 AM, qBittorrent leaking your IP because gluetun's network namespace was misconfigured, Authelia sessions that don't persist across subdomains, NGINX Proxy Manager forwarding wrong headers to *arr services. I hit every single one of these in the years of running my own stack. Cortex Core is the result.

## Architecture

```
                                    ┌─────────────────────┐
                                    │  ntfy (port 8090)   │ ← push alerts
                                    └──────────▲──────────┘
                                               │
       ┌───────────────────┐    ┌──────────────┴───────────────┐
       │     Internet      │───▶│  NGINX Proxy Manager (80/443)│
       └───────────────────┘    │       + CrowdSec firewall    │
                                └──────────────┬───────────────┘
                                               │
                                               ▼
                                    ┌─────────────────────┐
                                    │  Authelia (2FA)     │
                                    └──────────┬──────────┘
                                               │
              ┌────────────────────────────────┼────────────────────────────┐
              ▼                                ▼                            ▼
    ┌───────────────────┐        ┌───────────────────┐        ┌─────────────────────┐
    │  Sonarr / Radarr  │        │      Plex         │        │  Tautulli, etc.     │
    │     Prowlarr      │        │  (host network)   │        └─────────────────────┘
    └─────────┬─────────┘        └───────────────────┘
              │
              ▼
    ┌───────────────────┐         ┌────────────────────┐
    │   qBittorrent     │────────▶│   Gluetun (VPN)    │ ← all torrent traffic
    │ (network=gluetun) │         └────────────────────┘
    └───────────────────┘
```

## What's included

| Service | Port | Purpose |
|---|---|---|
| **Sonarr** | 8989 | TV show automation |
| **Radarr** | 7878 | Movie automation |
| **Prowlarr** | 9696 | Indexer manager (auto-syncs to Sonarr/Radarr) |
| **qBittorrent** | 8111 | Torrent client (tunneled through Gluetun) |
| **Gluetun** | — | VPN container, hosts qBittorrent's network |
| **Plex** | 32400 | Media server (host network for Plex Discovery) |
| **Tautulli** | 8181 | Plex statistics, history, notifications |
| **Flaresolverr** | 8191 | Bypass Cloudflare protection on indexers |
| **NGINX Proxy Manager** | 80, 443, 81 | Reverse proxy with web UI + Let's Encrypt |
| **Authelia** | 9091 | 2FA portal in front of NGINX |
| **ntfy** | 8090 | Self-hosted push notifications |
| **Uptime Kuma** | 3001 | Uptime monitor |
| **CrowdSec** | 8180 | Community firewall reading NPM logs |
| **Watchtower** | — | Image update notifications |

## Requirements

- **OS**: Linux (tested on Debian 12 and Ubuntu 22.04+)
- **Docker**: 24+ with Compose v2 plugin
- **VPN account** with WireGuard support (Mullvad, ProtonVPN, NordVPN, AirVPN, IVPN, Surfshark, etc.)
- **Plex account** for activation (free tier works)
- **Disk**: media library on the same filesystem as the downloads directory (hardlink support)
- **RAM**: 4 GB minimum, 8 GB recommended for smooth Plex transcoding fallback
- **CPU**: 2+ cores. GPU optional but accelerates Plex transcoding

## Quick start

```bash
git clone https://github.com/pdegidio/cortex-core.git
cd cortex-core
chmod +x install.sh
./install.sh
```

The installer asks for your paths, VPN credentials, timezone, and Plex claim token, writes a complete `.env`, creates all required directories, and brings up the stack.

If you prefer manual configuration:

```bash
cp .env.example .env
$EDITOR .env       # fill in your values
docker compose pull
docker compose up -d
```

## After install — first 30 minutes

The stack is up but you have to wire it together. In this order:

1. **NGINX Proxy Manager** at `http://HOST:81` — log in with `admin@example.com` / `changeme`, change the password immediately, then add proxy hosts for all the services you want exposed (typically Sonarr, Radarr, Plex, Tautulli, ntfy).
2. **qBittorrent** at `http://HOST:8111` — log in with `admin` and the temporary password from `docker compose logs qbittorrent | grep "temporary password"`, change the password, set the download path to `/downloads`.
3. **Prowlarr** at `http://HOST:9696` — add your indexers, then add Sonarr and Radarr as Apps so it pushes indexers to them automatically.
4. **Sonarr** at `http://HOST:8989` — add qBittorrent as Download Client (host: `gluetun`, port: `8111`), set the root folder to `/tv`, configure quality profiles.
5. **Radarr** at `http://HOST:7878` — same setup as Sonarr but `/movies`.
6. **Plex** at `http://HOST:32400/web` — log in, add libraries pointing to `/media/TVSeries` and `/media/Movies`.
7. **Authelia** — copy `docs/authelia-configuration.yml.example` to `${CONFIG_DIR}/authelia/configuration.yml`, set the secrets, and configure it as a Forward Auth in NGINX Proxy Manager. See `docs/authelia-setup.md` for the full walkthrough.
8. **Tautulli** at `http://HOST:8181` — add Plex via "Plex Settings", auto-discover should find it on host network.
9. **Uptime Kuma** at `http://HOST:3001` — create your admin account, add monitors for everything above.
10. **ntfy subscription** — install the ntfy app on your phone and subscribe to the topic you set in `.env`.

## The 30+ gotchas

These are the issues you'd hit yourself within the first weekend. Each is documented in `docs/troubleshooting.md` with the fix:

- Docker subnet exhaustion past ~30 networks (the one that breaks everything at 2 AM)
- Gluetun + qBittorrent same-compose `network_mode: service:gluetun` and depends_on ordering
- Why `network_mode: host` for Plex but not for anything else
- HE-AAC and TrueHD playback on Plex without transcoding
- Prowlarr Flaresolverr integration for Cloudflare-protected indexers
- Authelia session handling across subdomains (the `default_redirection_url` trap)
- NGINX Proxy Manager forwarding the right headers to *arr services
- Hardlinks: why `MEDIA_DIR` and `DOWNLOADS_DIR` must be on the same filesystem
- qBittorrent on Gluetun: incoming port forwarding for trackers
- CrowdSec reading NPM logs: log format selection and parser tuning
- Plex `network_mode: host` and Docker network conflicts
- Watchtower in monitor-only vs auto-update: the right default for *arr stacks
- ...26 more in `docs/troubleshooting.md`

## File layout after install

```
cortex-core/
├── docker-compose.yml
├── .env                     ← your secrets (NEVER commit this)
├── install.sh
├── README.md
├── README.it.md             ← Italian version
├── LICENSE                  ← MIT
├── CHANGELOG.md
├── docs/
│   ├── troubleshooting.md   ← the 30+ gotchas
│   ├── authelia-setup.md
│   ├── authelia-configuration.yml.example
│   └── npm-proxy-config.md
└── config/                  ← created by install.sh
    ├── sonarr/
    ├── radarr/
    ├── prowlarr/
    ├── qbittorrent/
    ├── gluetun/
    ├── plex/
    ├── tautulli/
    ├── authelia/
    ├── nginx-proxy-manager/
    ├── ntfy/
    ├── uptime-kuma/
    └── crowdsec/
```

## Going further

Cortex Core is a complete media stack. If you want to add **AI-powered log monitoring** on top — daily digests via ntfy generated by a local LLM that reads your container logs — pair it with [Cortex](https://github.com/pdegidio/cortex-homelab), the AI monitor that started this project family. Bundle available as **Cortex Pro**.

If you also want **intelligent media transcoding** (HEVC/AV1 with NVENC, HDR→SDR for older clients, Sonarr/Radarr-aware automation, AI-assisted decisions), the upcoming **Cortex Stream** module adds that layer.

## License

MIT — see [LICENSE](LICENSE). Commercial use is allowed and encouraged.

## Support

- Issues: [GitHub Issues](https://github.com/pdegidio/cortex-core/issues)
- Discussions: [GitHub Discussions](https://github.com/pdegidio/cortex-core/discussions)
- Italian: see [README.it.md](README.it.md)

## Want to support the project?

Two ways to back this:

**Get just Cortex Core (€25)** with email support and update notifications:
👉 [paolodegidio.gumroad.com/l/wdssne](https://paolodegidio.gumroad.com/l/wdssne)

**Get the Pro bundle (€35)** — Cortex Core + the AI log monitor (Cortex), 20% off vs buying separately:
👉 [paolodegidio.gumroad.com/l/xixnpn](https://paolodegidio.gumroad.com/l/xixnpn)

The GitHub version is and will stay 100% free under MIT.

