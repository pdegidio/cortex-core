# Troubleshooting — the 30+ gotchas

Things that look obvious in hindsight but cost a homelabber a weekend each. Symptoms first, fix at the bottom of each entry.

---

## 1. Docker subnet exhaustion past ~30 networks

**Symptom**: random containers refuse to start with `Pool overlaps with other one on this address space`.

**Cause**: Docker assigns `/16` networks by default from the `172.17.0.0/12` pool. After ~30 networks the pool is exhausted, and the next compose-up fails.

**Fix**: edit `/etc/docker/daemon.json` and force smaller subnets:
```json
{ "default-address-pools": [ { "base": "172.20.0.0/16", "size": 24 } ] }
```
Then `systemctl restart docker`. You now get `/24`s, allowing 256 networks instead of 16.

---

## 2. Gluetun + qBittorrent network namespace ordering

**Symptom**: qBittorrent starts, gluetun isn't ready, qBit binds to wrong network, no traffic at all or — worse — leaks your real IP.

**Cause**: `network_mode: service:gluetun` requires gluetun to be running first. `depends_on` doesn't wait for the network to be actually live by default.

**Fix**: in `docker-compose.yml`, qBittorrent uses `depends_on: gluetun: condition: service_started`. If you swap the image to a slower-starting variant, switch to `condition: service_healthy` and add a healthcheck to gluetun.

---

## 3. Plex on host network conflicts with Docker subnet

**Symptom**: Plex Discovery doesn't find the server on LAN, or Plex web shows "Server is not reachable".

**Cause**: Plex uses host networking for proper UPnP/DLNA discovery. Other containers on bridge networks can collide on Plex's ports if you happened to expose them.

**Fix**: Plex must keep `network_mode: host`. Don't expose ports 32400, 32410-32414, 1900, 5353, 8324, 32469 in any other container.

---

## 4. HE-AAC and TrueHD transcoding on Plex Apple TV

**Symptom**: every TrueHD playback transcodes, melting your CPU.

**Cause**: Apple TV doesn't direct-play TrueHD. Plex falls back to transcoding, which costs CPU.

**Fix**: in Sonarr/Radarr custom formats, prefer DTS/EAC3/AAC over TrueHD. Or use Mediabot/Cortex Stream to remux TrueHD → EAC3 on import.

---

## 5. Prowlarr + Flaresolverr integration

**Symptom**: indexer searches return 0 results on Cloudflare-protected sites.

**Cause**: Prowlarr can't bypass Cloudflare's challenge by itself. Flaresolverr exists exactly for this.

**Fix**: in Prowlarr → Settings → Indexers → Add → Flaresolverr. Host: `http://flaresolverr:8191/`. Tag the protected indexers with the flaresolverr tag.

---

## 6. Authelia session across subdomains

**Symptom**: log in to `sonarr.example.com`, navigate to `radarr.example.com`, prompted to log in again.

**Cause**: Authelia session cookie is bound to its own domain by default. You need to set the parent domain in Authelia's `session.domain`.

**Fix**: in `configuration.yml`:
```yaml
session:
  name: authelia_session
  domain: example.com   # NOT sonarr.example.com
  same_site: lax
  expiration: 1h
```

---

## 7. NGINX Proxy Manager forwarding wrong headers to *arr

**Symptom**: Sonarr/Radarr show 401 Unauthorized when you proxy them, or sessions get logged out.

**Cause**: NPM's default proxy config doesn't forward `X-Forwarded-For`, `X-Forwarded-Proto`, or `X-Forwarded-Host`.

**Fix**: in NPM's proxy host → Advanced tab, paste:
```
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
proxy_set_header X-Forwarded-Proto $scheme;
proxy_set_header X-Forwarded-Host $host;
proxy_set_header X-Real-IP $remote_addr;
```

Also enable WebSocket support and HTTP/2.

---

## 8. Hardlinks: MEDIA_DIR and DOWNLOADS_DIR must be on the same filesystem

**Symptom**: Sonarr/Radarr import takes forever or fills disk: it's copying instead of hardlinking.

**Cause**: Hardlinks only work within a single filesystem. If `/srv/media` and `/srv/downloads` are on different mounts, Sonarr falls back to copy.

**Fix**: put both on the same filesystem (typical: `/srv/data/media` and `/srv/data/downloads`). Verify with `stat -f --format='%i' "$MEDIA_DIR" "$DOWNLOADS_DIR"` — same inode = same filesystem.

---

## 9. qBittorrent tracker errors after VPN reconnect

**Symptom**: torrents stop seeding, trackers show "connection refused".

**Cause**: Gluetun got a new IP, but qBittorrent is still binding to the old VPN IP for outgoing connections.

**Fix**: in qBittorrent → Tools → Options → Connection, set Network Interface to `tun0` (Gluetun's tunnel). Cortex Core configures this automatically on first run.

---

## 10. CrowdSec parser tuning for NPM logs

**Symptom**: CrowdSec runs but never bans anything.

**Cause**: NPM log format is custom. Default CrowdSec parser doesn't match.

**Fix**: enable the NPM collection: `docker exec crowdsec cscli collections install crowdsecurity/nginx-proxy-manager`. Then ensure NPM logs are mounted read-only at `/var/log/npm` (Cortex Core does this).

---

## 11. Watchtower auto-update on *arr is dangerous

**Symptom**: Sonarr v4 broke compatibility with your indexers and you didn't notice for two days.

**Cause**: auto-update means breaking changes hit your stack the moment they ship.

**Fix**: keep `WATCHTOWER_MONITOR_ONLY=true` and let Watchtower notify you via ntfy. Apply manually after reading release notes.

---

## 12. Plex claim token expiration

**Symptom**: Plex container starts but `/web` shows "claim this server".

**Cause**: claim tokens are valid 4 minutes. If Plex took longer than that to start, the token expired.

**Fix**: get a fresh token at https://plex.tv/claim, set `PLEX_CLAIM` in `.env`, run `docker compose up -d plex` immediately.

---

## 13. Gluetun health check too lenient

**Symptom**: VPN connection silently drops, qBittorrent leaks your real IP for hours.

**Cause**: default Gluetun healthcheck interval is too long.

**Fix**: in `.env` set `HEALTH_VPN_DURATION_INITIAL=30s` and add to gluetun environment: `HEALTH_TARGET_ADDRESS=cloudflare.com:443`. Cortex Core enables stricter health by default.

---

## 14. PUID/PGID inconsistency across containers

**Symptom**: Sonarr can't write to `/tv`, qBittorrent can't read `/downloads`.

**Cause**: containers run as different UIDs, owning files differently.

**Fix**: set `PUID` and `PGID` to the same values in `.env` for all containers. Run `chown -R $PUID:$PGID $MEDIA_DIR $DOWNLOADS_DIR $CONFIG_DIR` once after install.

---

## 15. Sonarr "Remote Path Mappings" misconfiguration

**Symptom**: Sonarr says "no files found" after qBittorrent reports completion.

**Cause**: qBittorrent reports paths from inside its own container (`/downloads/...`), Sonarr expects them to match its own mount layout.

**Fix**: if both services use `/downloads` as the same mount path, no mapping needed. Otherwise, in Sonarr → Settings → Download Clients → qBittorrent → Show Advanced → Remote Path Mappings, map qBit's path to Sonarr's path.

---

## 16. Prowlarr Auto-Sync to *arr requires API keys

**Symptom**: Prowlarr says "App not connected".

**Cause**: Prowlarr needs each *arr's API key to push indexers automatically.

**Fix**: copy each *arr's API key (Settings → General → API Key), paste into Prowlarr → Settings → Apps → Add → Sonarr/Radarr. Test connection. Leave Sync Profiles default.

---

## 17. Plex direct-play vs transcoding decision

**Symptom**: certain files always transcode even on capable clients.

**Cause**: codec, container, or audio combo isn't direct-playable on the client. Apple TV in particular: HEVC 10-bit 1080p is fine but HEVC HDR triggers tone-mapping transcoding on non-HDR displays.

**Fix**: identify problem files via Tautulli → Activity → Stream details. Use Cortex Stream / Mediabot to convert to a direct-play-friendly profile.

---

## 18. NPM Let's Encrypt requires public port 80

**Symptom**: cert renewal fails with "Could not connect to authentication endpoint".

**Cause**: Let's Encrypt HTTP-01 challenge requires port 80 reachable from the internet.

**Fix**: forward port 80 from your router to the host. If you can't, use DNS-01 challenge (NPM supports Cloudflare, DigitalOcean, etc.).

---

## 19. CrowdSec collections drift over time

**Symptom**: new attack patterns aren't caught.

**Cause**: collections need updates.

**Fix**: weekly run `docker exec crowdsec cscli hub upgrade && cscli hub update`. Or schedule via cron/systemd timer.

---

## 20. ntfy topic naming clashes with public sender

**Symptom**: random people send messages to your topic.

**Cause**: ntfy topics are not authenticated by default — anyone who knows the name can send.

**Fix**: use a long, random topic name (`homelab-system-7f8a2b9c`). For real authentication, enable ntfy auth via `auth-file` and `auth-default-access=deny-all`.

---

## 21. Plex DLNA on host network

**Symptom**: smart TV doesn't see Plex via DLNA.

**Cause**: DLNA requires multicast (UDP port 1900). Bridge networks can't relay multicast to the host LAN by default.

**Fix**: keep Plex on `network_mode: host` (Cortex Core does). Don't try to put it on bridge.

---

## 22. Tautulli connecting to Plex on localhost

**Symptom**: Tautulli auto-discovery shows "no Plex Media Servers detected".

**Cause**: Tautulli (on bridge network) can't reach Plex on `127.0.0.1:32400`. Plex is on host network.

**Fix**: in Tautulli setup, use the host's LAN IP (e.g., `192.168.1.10:32400`), not `localhost`.

---

## 23. Sonarr import: "file is in use"

**Symptom**: import fails, log says file is locked.

**Cause**: qBittorrent still has a file handle open during seeding.

**Fix**: in Sonarr → Settings → Media Management, enable "Use Hardlinks instead of Copy". Hardlinks coexist with the seeding file.

---

## 24. Authelia password hashing: bcrypt vs argon2

**Symptom**: Authelia crashes with "invalid password format" when reading `users.yml`.

**Cause**: hash algorithm in `users.yml` doesn't match `authentication_backend.file.password.algorithm`.

**Fix**: generate hash with `docker run --rm authelia/authelia:latest authelia hash-password 'yourpass'` and use exactly that algorithm in `configuration.yml`.

---

## 25. NPM and WebSockets for *arr UIs

**Symptom**: Sonarr/Radarr UI loads but never updates progress in real time.

**Cause**: WebSockets disabled in NPM proxy host.

**Fix**: in NPM proxy host → Edit → Details → enable "Websockets Support".

---

## 26. Gluetun killswitch leaks during DNS resolution

**Symptom**: brief moments where qBit traffic uses real ISP DNS.

**Cause**: default Gluetun config allows local DNS bypass.

**Fix**: in gluetun env: `DNS_KEEP_NAMESERVER=off` and `DNS_ADDRESS=1.1.1.1`. All DNS goes through the tunnel.

---

## 27. Docker custom network DNS via 127.0.0.11

**Symptom**: containers in the same compose can't resolve each other by service name.

**Cause**: Docker's embedded DNS server runs at `127.0.0.11` only on user-defined networks, not on the default bridge.

**Fix**: always declare named networks in compose. Cortex Core uses `cortex_frontend` and `cortex_backend`, both with embedded DNS.

---

## 28. Plex transcoding fills /tmp in RAM

**Symptom**: server runs out of RAM during 4K transcode, OOMKiller hits everything.

**Cause**: Plex transcodes to `/transcode` which by default lives in tmpfs.

**Fix**: in Plex → Settings → Transcoder → Transcoder temporary directory, point to a large SSD path mounted into the container. Add to compose: `- /var/tmp/plex-transcode:/transcode` and set the same path in Plex.

---

## 29. Watchtower notification format with shoutrrr+ntfy

**Symptom**: Watchtower notifications come through but body is empty.

**Cause**: shoutrrr's generic webhook doesn't post the body in the format ntfy expects.

**Fix**: use `WATCHTOWER_NOTIFICATION_URL=generic+http://ntfy/topic?title=Watchtower&template=plain`. Cortex Core sets this correctly by default.

---

## 30. *arr API key rotation breaks Prowlarr sync

**Symptom**: after regenerating API key, Prowlarr stops syncing indexers to that *arr.

**Cause**: Prowlarr stored the old key in its config and doesn't auto-refresh.

**Fix**: in Prowlarr → Settings → Apps → edit the *arr → paste new API key → Test → Save.

---

## 31. CrowdSec false positives from benign scanners

**Symptom**: legit services like Uptime Kuma trip CrowdSec and get banned.

**Cause**: high-frequency probes from monitoring tools trigger generic scanner detection.

**Fix**: whitelist your internal LAN in `/etc/crowdsec/parsers/s02-enrich/whitelists.yaml`:
```yaml
name: crowdsecurity/whitelists
description: Whitelist internal LAN
whitelist:
  reason: "internal LAN"
  ip:
    - "192.168.0.0/16"
    - "10.0.0.0/8"
```
Then `docker compose restart crowdsec`.

---

## 32. Sonarr/Radarr v4 migration breaking webhook receivers

**Symptom**: after upgrading Sonarr to v4, downstream webhook integrations (Notifiarr, custom scripts) stop working.

**Cause**: v4 changed webhook payload schema (`series` → `series.id`, etc.).

**Fix**: in Sonarr → Settings → Connect → edit your webhook → click "Test" → check the new payload. Update receivers accordingly. The Cortex stack ships with example payloads in `docs/webhook-payloads-v4.md`.

---

## Submit your own

Hit a gotcha not in this list? Open an issue or PR at https://github.com/pdegidio/cortex-core. Real fixes from real homelabs are exactly what makes this document useful.
