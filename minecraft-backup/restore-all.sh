#!/bin/bash
# Restore the Minecraft server (world + tunnel + everything) on a fresh runner.
# Usage (as root, from a clone of leloush-x/temp):
#   bash minecraft-backup/restore-all.sh '<secrets-passphrase>'
# Secrets archive searched at: /home/mc-secrets-backup.enc (if present).
# Without a passphrase/secrets file it still installs everything and then
# tells you the playit claim + tunnel steps (new tunnel = new token/address).
set -euo pipefail
BACKUP_DIR="$(cd "$(dirname "$0")" && pwd)"
MC=/opt/minecraft
PASS="${1:-${MC_SECRETS_PASSPHRASE:-}}"

echo "== Prerequisites check =="
java -version 2>&1 | grep -q '"25' || { echo "ERROR: Java 25 required (GitHub ubuntu runners ship it by default)"; exit 1; }
command -v tmux curl tar openssl >/dev/null

echo "== Download server + plugins =="
mkdir -p "$MC/plugins/Geyser-Spigot" "$MC/plugins/floodgate"
curl -fsSL -o "$MC/purpur.jar" https://api.purpurmc.org/v2/purpur/26.3/2662/download
curl -fsSL -o "$MC/plugins/Geyser-Spigot.jar" https://download.geysermc.org/v2/projects/geyser/versions/latest/builds/latest/downloads/spigot
curl -fsSL -o "$MC/plugins/floodgate-spigot.jar" https://download.geysermc.org/v2/projects/floodgate/versions/latest/builds/latest/downloads/spigot
curl -fsSL -o "$MC/plugins/ViaVersion.jar" https://ci.viaversion.com/job/ViaVersion/1548/artifact/build/libs/ViaVersion-5.13.3-SNAPSHOT.jar

echo "== Restore configs + world from backup =="
cp -a "$BACKUP_DIR/server.properties" "$BACKUP_DIR/eula.txt" "$BACKUP_DIR/start.sh" \
      "$BACKUP_DIR/bukkit.yml" "$BACKUP_DIR/spigot.yml" "$BACKUP_DIR/purpur.yml" \
      "$BACKUP_DIR/commands.yml" "$BACKUP_DIR/config" "$MC/"
cp -a "$BACKUP_DIR/plugins/Geyser-Spigot/config.yml" "$MC/plugins/Geyser-Spigot/config.yml"
cp -a "$BACKUP_DIR/plugins/floodgate/config.yml" "$MC/plugins/floodgate/config.yml"
rm -rf "$MC/world"
cp -a "$BACKUP_DIR/world" "$MC/world"
rm -f "$MC/world/session.lock"
chmod +x "$MC/start.sh"
cp -a "$BACKUP_DIR/restart-all.sh" "$MC/restart-all.sh"
chmod +x "$MC/restart-all.sh"

echo "== Install ngrok + playit agents =="
curl -fsSL https://bin.ngrok.com/c/bNyj1mQVY4c/ngrok-v3-stable-linux-amd64.tgz | tar -xz -C /usr/local/bin
curl -fsSL https://packages.playit.gg/install.sh | bash -s -- -y

echo "== Restore secrets (if passphrase + archive given) =="
if [ -n "$PASS" ] && [ -f /home/mc-secrets-backup.enc ]; then
  rm -rf /tmp/restore-secrets && mkdir -p /tmp/restore-secrets
  openssl enc -d -aes-256-cbc -pbkdf2 -pass pass:"$PASS" -in /home/mc-secrets-backup.enc | tar xzf - -C /tmp/restore-secrets
  install -m 600 /tmp/restore-secrets/playit.toml /etc/playit/playit.toml
  mkdir -p /root/.config/ngrok && cp -a /tmp/restore-secrets/ngrok.yml /root/.config/ngrok/ngrok.yml
  install -m 600 /tmp/restore-secrets/playit-nethernet.token "$MC/plugins/Geyser-Spigot/playit-nethernet.token"
  cp -a /tmp/restore-secrets/floodgate-key.pem "$MC/plugins/floodgate/key.pem"
  if [ -d /tmp/restore-secrets/nethernet ]; then
    rm -rf "$MC/plugins/Geyser-Spigot/nethernet"
    cp -a /tmp/restore-secrets/nethernet "$MC/plugins/Geyser-Spigot/nethernet"
  fi
  echo "Secrets restored. NOTE: if you create a NEW playit tunnel instead of reusing"
  echo "the backed-up one, delete $MC/plugins/Geyser-Spigot/nethernet before starting"
  echo "and update the Geyser token + advertise-addresses from Configuration help."
else
  echo "No secrets restored: run 'playit setup', claim the agent in the playit"
  echo "dashboard, create a Minecraft Bedrock (NetherNet) tunnel, copy its token"
  echo "to $MC/plugins/Geyser-Spigot/playit-nethernet.token (chmod 600), set"
  echo "'token: file:...' + advertise-addresses in Geyser config, and run:"
  echo "  ngrok config add-authtoken <TOKEN_FROM_ngrok_dashboard>"
fi

echo "== Start everything =="
bash "$MC/restart-all.sh"
echo "DONE. Java address is printed above (ngrok). Bedrock: playit tunnel domain : 19132."
