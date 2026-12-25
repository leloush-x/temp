#!/bin/bash
# 1-button restart: playit + Minecraft + ngrok, then verify and print join addresses.
# Run on the server as root:  /opt/minecraft/restart-all.sh
# Warning: restarts Minecraft (players are kicked) and ngrok (Java address changes).
set -u
cd /opt/minecraft || exit 1

echo "== Restart playit =="
systemctl restart playit 2>/dev/null || true

echo "== Restart Minecraft (graceful stop) =="
if tmux has-session -t minecraft 2>/dev/null; then
  tmux send-keys -t minecraft 'stop' Enter
  for i in $(seq 1 30); do
    tmux has-session -t minecraft 2>/dev/null || break
    sleep 1
  done
  tmux kill-session -t minecraft 2>/dev/null || true
fi
tmux new-session -d -s minecraft -c /opt/minecraft /opt/minecraft/start.sh

echo "== Restart ngrok (Java address will change) =="
tmux kill-session -t ngrok 2>/dev/null || true
tmux new-session -d -s ngrok 'ngrok tcp 25565'

sleep 25
echo "== Verify =="
tmux ls
systemctl is-active playit || true
ss -tulnp | grep -E '25565|19132' || true
grep -E "Done \(|Registered with" logs/latest.log | tail -4
echo "Java (ngrok): $(curl -s http://127.0.0.1:4040/api/tunnels | grep -o 'tcp://[^"]*')"
grep -i "Registered with" logs/latest.log | tail -1
echo "Bedrock: use the tunnel domain from playit dashboard / Registered line above, port 19132"
