# Minecraft Server — Agent Setup & Restore Guide

Last rebuilt: 2026-12-25 (fresh GitHub Actions runner via Serveo, workflow in this `temp` repo).
Live backup snapshot: `minecraft-backup/` in this repo. Secrets are **not** in this repo
(the repo is public) — an encrypted secrets archive is kept locally by the owner;
its passphrase is held by the owner only and is intentionally not written here.

Current live state (verified 2026-12-25 18:40 UTC):

- Bedrock phone join **succeeded** at 18:40:08 UTC (player spawned in world) via
  `lotion-spark.tun.ply.gg:19132` after clearing stale Geyser provider-state (see Pitfalls).
- Java: ngrok `tcp 25565` (address rotates every restart; at snapshot `2.tcp.ngrok.io:23371`).
- Bedrock: playit NetherNet tunnel `lotion-spark.tun.ply.gg:19132`, UDP allocation
  `147.185.221.220:61459` at snapshot time — always re-check the dashboard/API on restore.
- Geyser live config: `transport: nethernet`, `webrtc-port: 0`, signaling `nxs`
  (token via private token file), `advertise-addresses: [147.185.221.220:61459]`,
  `auth-type: floodgate`. Debug logging was left **on** on the live server for diagnosis;
  the backup copy in this repo has debug set **off** — turn live debug off when the server is empty.
- 1-button scripts live in `minecraft-backup/`: `restart-all.sh` (restart playit+Minecraft+ngrok
  on the live server and print addresses) and `restore-all.sh` (fresh-runner restore from this
  backup + optional encrypted secrets). Copy `restart-all.sh` to `/opt/minecraft/` on the server.

## What runs

```
Java PC ──TCP──> ngrok (tcp 25565) ──────────────> Purpur 127.0.0.1:25565
Bedrock phone ──signaling TCP via playit──> Geyser NetherNet (UDP 19132 local)
Bedrock phone ──WebRTC UDP via playit relay──> Geyser (UDP 19132 local)
                Geyser translates Bedrock protocol 2259 -> Java (26.3, via ViaVersion bridge)
                Floodgate: Xbox identity -> player (auth-type: floodgate, username-prefix ".")
Purpur 26.3 (build 2662) on Java 25 (Temurin), heap 6G, Aikar G1GC flags in start.sh
Sessions: tmux `minecraft`, tmux `ngrok`; playit runs as systemd service `playit`
```

## Fresh install (new runner)

Prereqs present on GitHub `ubuntu-latest` runners: Java 25 default (`java -version`),
tmux, curl, tar, python3, Docker (unused). RAM 15Gi, 4 vCPU → heap 6G is right-sized.

```bash
mkdir -p /opt/minecraft/plugins && cd /opt/minecraft
curl -fsSL -o purpur.jar https://api.purpurmc.org/v2/purpur/26.3/2662/download
curl -fsSL -o plugins/Geyser-Spigot.jar https://download.geysermc.org/v2/projects/geyser/versions/latest/builds/latest/downloads/spigot
curl -fsSL -o plugins/floodgate-spigot.jar https://download.geysermc.org/v2/projects/floodgate/versions/latest/builds/latest/downloads/spigot
curl -fsSL -o plugins/ViaVersion.jar https://ci.viaversion.com/job/ViaVersion/1548/artifact/build/libs/ViaVersion-5.13.3-SNAPSHOT.jar
printf 'eula=true\n' > eula.txt
cat > server.properties <<'EOF'
motd=Purpur 26.3 Optimized Server
server-port=25565
online-mode=false
enforce-secure-profile=false
enforce-whitelist=false
white-list=false
max-players=20
view-distance=8
simulation-distance=6
gamemode=survival
difficulty=easy
level-name=world
enable-query=false
sync-chunk-writes=false
EOF
```

`start.sh` (in backup): `java -Xms6G -Xmx6G` + Aikar G1GC flags `-jar /opt/minecraft/purpur.jar --nogui`.

First start generates all configs/world. **Stop the server before editing configs.**
Then apply optimizations (verify each with grep after sed):

- `purpur.yml`: villager lobotomize `enabled: true` (find `lobotomize:` line number first, edit next line)
- `config/paper-world-defaults.yml`: `optimize-explosions: true`,
  `redstone-implementation: ALTERNATE_CURRENT`,
  `entity-per-chunk-save-limit`: arrow 16, ender_pearl 8, experience_orb 16
- `bukkit.yml`: `spawn-limits.monsters: 50`

## Tunnels

### Java — ngrok (TCP)

```bash
curl -fsSL https://bin.ngrok.com/c/bNyj1mQVY4c/ngrok-v3-stable-linux-amd64.tgz | tar -xz -C /usr/local/bin
ngrok config add-authtoken <TOKEN_FROM_ngrok_dashboard>
tmux new-session -d -s ngrok 'ngrok tcp 25565'
curl -s http://127.0.0.1:4040/api/tunnels   # public_url changes on every restart
```

### Bedrock — playit (NetherNet tunnel)

```bash
curl -fsSL https://packages.playit.gg/install.sh | bash -s -- -y
playit setup   # in a tmux session; owner opens the claim link, logs in, approves agent
```

Owner then in playit dashboard: **Tunnels → New tunnel → Minecraft Bedrock → With Geyser**
(experimental), local port **19132**, create. Open tunnel → **Configuration help → Geyser → Copy**
and merge into `plugins/Geyser-Spigot/config.yml` (keep `address: 0.0.0.0`, `port: 19132`,
`java.auth-type: floodgate`). The copied settings include
`signaling.mode: nxs`, `stun-discovery: false`, endpoint `https://nethernet.playit.gg`,
a private token, and `advertise-addresses` with the tunnel's UDP allocation.
Never commit the literal token to this public repo: store it in
`plugins/Geyser-Spigot/playit-nethernet.token` (chmod 600) and reference
`token: file:/opt/minecraft/plugins/Geyser-Spigot/playit-nethernet.token` (Geyser supports this).
The token can also be fetched server-side from playit's API (`POST /v1/tunnels/list`,
`Authorization: Agent-Key <agent secret from /etc/playit/playit.toml>`, field `nethernet_token`)
— never print it.

Restart the Minecraft server; success = log line
`Registered with the external signaling service. Players can join at https://<tunnel-domain>:19132`.
Bedrock players join: **Play → Servers → Add Server** → tunnel domain (e.g. from dashboard
“Copy address”) : **19132**. Accept the trust prompt if shown.

## Restart everything

1-button (live server, kicks players + changes the ngrok address):

```bash
/opt/minecraft/restart-all.sh   # source: minecraft-backup/restart-all.sh in this repo
```

Fresh-runner restore (world + tunnel + everything):

```bash
bash minecraft-backup/restore-all.sh '<secrets-passphrase>'  # passphrase optional; see Backup / restore
```

Manual equivalent:

```bash
tmux send-keys -t minecraft stop Enter   # graceful, wait ~10s
systemctl restart playit                 # agent daemon (tunnels re-sync, check its log)
tmux new-session -d -s minecraft -c /opt/minecraft /opt/minecraft/start.sh
tmux kill-session -t ngrok; tmux new-session -d -s ngrok 'ngrok tcp 25565'
sleep 30; grep -E "Done \(|Registered with" /opt/minecraft/logs/latest.log
ss -tulnp | grep -E '25565|19132'
curl -s http://127.0.0.1:4040/api/tunnels | grep -o 'public_url[^,]*'
```

## Verify

- Java: Server List Ping to the ngrok address returns Purpur 26.3 / MOTD / 0-20 players;
  mcstatus API `https://api.mcstatus.io/v2/status/java/<ngrok-host:port>` → `online:true`.
- Bedrock: **real phone join is the only valid test.** mcstatus Bedrock uses RakNet ping and
  will show **Offline** for a NetherNet signaling address (`:19132`) even when Bedrock joins
  work — do not chase that. (In an earlier experiment RakNet at the playit UDP allocation
  made mcstatus show Online, but Bedrock 26.60+ clients join via NetherNet and fail with
  Terracotta/`InitialConnection-149` on the RakNet-only path.)
- Geyser upstream bug: Bedrock 26.70/26.71 may abort after `ClientCacheStatusPacket`
  (GeyserMC issue #7006). Diagnosis: set `debug-mode: true` and `nethernet-debug: true`
  in Geyser config, restart, retry a join, read `latest.log`, then turn debug off again
  (nethernet-debug spams a ping line every second).

## Pitfalls

- `white-list=true` + empty `whitelist.json` silently rejects everyone — keep
  `white-list=false` unless you actually maintain a whitelist (`/whitelist add <name>`, Bedrock via Floodgate `fwhitelist add <gamertag>`).
- Changing the playit tunnel/token: also clear `plugins/Geyser-Spigot/nethernet/`
  (provider-state + identity) while the server is stopped. Otherwise Geyser keeps
  re-registering the old instance/URL (proven 2026-12-25: new token still showed the old
  `lotion-fabrics` join URL + Bedrock joins failed with Terracotta/`InitialConnection-149`;
  after clearing it, registration became the new `lotion-spark` instance and a phone joined).
- `enforce-secure-profile=false` is required or Bedrock players can't chat.
- `online-mode=false` (chosen for cracked/Floodgate joining): anyone can use any
  Java username — don't grant OP by name blindly.
- New runner = new SSH host key: local `ssh-keygen -R '[tmpbc9dee2dc9f8d81b3907]:2222'`, accept `yes` once, fingerprint must match on both attempts.
- Runner jobs die at 360 minutes: back up **before** the dump. Stop Minecraft for a
  consistent world copy, delete `world/session.lock` from the backup.

## Backup / restore

Snapshot in this repo: `minecraft-backup/` = plain tar contents (configs with
`management-server-secret` redacted, Geyser/Floodgate configs, `start.sh`, full `world/`).
No jars (re-download per URLs above), no logs, **no secrets**.

Secrets (playit agent secret `playit.toml`, ngrok config, Geyser nethernet token,
Floodgate `key.pem`, full `server.properties`) are in one AES-256-CBC/PBKDF2 encrypted
archive kept **locally by the owner** (not in this public repo). Restore:

```bash
openssl enc -d -aes-256-cbc -pbkdf2 -pass pass:'<OWNER_PASSPHRASE>' \
  -in mc-secrets-backup.enc | tar xzf - -C /tmp/restore-secrets
# then install files back: /etc/playit/playit.toml (chmod 600 via install -m),
# ~/.config/ngrok/ngrok.yml, plugins/Geyser-Spigot/playit-nethernet.token (600),
# plugins/floodgate/key.pem, and server.properties if wanted.
```

If the encrypted archive or its passphrase is lost, regenerate instead of restoring:
re-claim a new playit agent + recreate the tunnel (new token/address), copy a fresh
ngrok token from the ngrok dashboard, let Floodgate make a new `key.pem`
(Bedrock linked accounts reset), and let the server regenerate its management secret.

Restore world/configs: extract `minecraft-backup/` into `/opt/minecraft/`
(remove any `world/session.lock`), re-download jars, apply tunnel tokens above,
restart everything, verify as in “Verify”.
