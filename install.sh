#!/usr/bin/env bash
# Strato installer, for any new Ubuntu machine (OVH, AWS, Hetzner, a box at home):
#
#   curl -fsSL https://raw.githubusercontent.com/veevardhan/strato-public/main/install.sh | sudo bash
#
# This starter holds no key and no Strato code. It asks for the install key you were given (SIK-XXXX-XXXX-XXXX-XXXX-XXXX,
# made in Strato Admin when the server was onboarded there, with its domain), activates it with Strato Admin for this
# machine (once: the same key is refused on any other server), and gets back this server's domain, its licence and its
# update access. It then downloads Strato's real installer through Strato Admin and runs it: an optional Tailscale
# sign-in, Strato with HTTPS, backups and automatic updates, SSH closed to the internet (web and Tailscale stay open),
# and a one-time link where you choose Strato's password and add a passkey.
#
# Without questions:
#   curl -fsSL .../install.sh | sudo STRATO_INSTALL_KEY=SIK-... bash -s -- --host-name acme --yes [--no-tailscale] [--keep-ssh]
#
# Source: deploy/install/public-install.sh in the Strato repository; the public repository strato-public carries a
# copy as install.sh. The real installer is deploy/install/strato-new-host.sh, inside the image.
set -euo pipefail

ADMIN_URL=${STRATO_ADMIN_URL:-https://console.grislygeneral.com}
ADMIN_URL=${ADMIN_URL%/}
INSTALLER=/app/host/deploy/install/strato-new-host.sh

# ---------------------------------------------------------------------------------------------------- status lines
# One line per step, "[4/10] Domain .......... ✓ what it found (12 s)", with a still-working line while a long step
# runs. What the commands print goes to the install log, shown when a step fails. The count runs on through the
# installer's scripts (STRATO_STEP, STRATO_STEPS), and so does the clock (STRATO_T0). Same block in public-install.sh,
# strato-new-host.sh and client-install.sh: change it in all three.
STEP=${STRATO_STEP:-0} STEPS=${STRATO_STEPS:-10} STRATO_T0=${STRATO_T0:-$(date +%s)}
if [ -t 1 ]; then
  C_OK=$'\033[32m' C_BAD=$'\033[31m' C_WARN=$'\033[33m' C_DIM=$'\033[2m' C_B=$'\033[1m' C_0=$'\033[0m' EL=$'\033[K'
else
  C_OK="" C_BAD="" C_WARN="" C_DIM="" C_B="" C_0="" EL=""
fi
STEP_HEAD="" STEP_T0=$SECONDS STEP_OPEN=0
span() { local s=$1; if [ "$s" -ge 60 ]; then printf '%d min %d s' $((s / 60)) $((s % 60)); else printf '%d s' "$s"; fi; }
took() { local s=$((SECONDS - STEP_T0)); [ "$s" -lt 3 ] || printf '%s (%s)%s' "$C_DIM" "$(span "$s")" "$C_0"; }
step() {
  [ "$STEP_OPEN" = 0 ] || echo
  STEP=$((STEP + 1)) STEP_T0=$SECONDS STEP_OPEN=1
  STEP_HEAD=$(printf '%s[%*d/%d]%s %-17s' "$C_B" "${#STEPS}" "$STEP" "$STEPS" "$C_0" "$1")
  printf '%s' "$STEP_HEAD"
}
mark() { [ "$STEP_OPEN" = 1 ] || printf '        '; printf '%s%s%s %s%s\n' "$1" "$2" "$C_0" "$3" "$4"; STEP_OPEN=0; }
ok() { mark "$C_OK" "✓" "$*" "$(took)"; }
skip() { mark "$C_DIM" "–" "$*" ""; }
warn() { mark "$C_WARN" "!" "$*" "$(took)"; }
note() { [ "$STEP_OPEN" = 0 ] || { echo; STEP_OPEN=0; }; printf '        %s\n' "$*"; }
die() {
  [ "$STEP_OPEN" = 0 ] || { printf '%s✗%s\n' "$C_BAD" "$C_0"; STEP_OPEN=0; }
  printf '\n%sstrato-install: %s%s\n' "$C_BAD" "$*" "$C_0" >&2
  exit 1
}
# run_long "what it is doing" command...: the command's output to the log; on a terminal the step's line says it is still
# working, and for how long
run_long() {
  local what=$1 pid rc=0 i=0 frames='|/-\'
  shift
  "$@" >>"$LOG" 2>&1 </dev/null &
  pid=$!
  if [ -t 1 ] && [ "$STEP_OPEN" = 1 ]; then
    while kill -0 "$pid" 2>/dev/null; do
      printf '\r%s%s%s %s, %s%s%s' "$STEP_HEAD" "$C_DIM" "${frames:$((i % 4)):1}" "$what" "$(span $((SECONDS - STEP_T0)))" "$C_0" "$EL"
      i=$((i + 1))
      sleep 1
    done
    printf '\r%s%s' "$STEP_HEAD" "$EL"
  fi
  wait "$pid" || rc=$?
  return "$rc"
}
# A failed step with the last lines of what its commands printed
die_log() {
  [ "$STEP_OPEN" = 0 ] || { printf '%s✗%s\n' "$C_BAD" "$C_0"; STEP_OPEN=0; }
  { echo; tail -n 12 "$LOG" 2>/dev/null | sed 's/^/    /'; echo "    (the whole log: $LOG)"; } >&2 || true
  die "$@"
}
# The install log: root's in /var/log, else in the user's home; made private before anything is written to it
if [ -z "${STRATO_INSTALL_LOG:-}" ]; then
  if [ "$(id -u)" = 0 ]; then STRATO_INSTALL_LOG=/var/log/strato-install.log; else STRATO_INSTALL_LOG=$HOME/strato-install.log; fi
fi
LOG=$STRATO_INSTALL_LOG
( umask 077; : >> "$LOG" ) 2>/dev/null || { LOG=$(mktemp /tmp/strato-install.XXXXXX.log); STRATO_INSTALL_LOG=$LOG; }
# ------------------------------------------------------------------------------------------------ end of status lines

[ "$(id -u)" = 0 ] || die "run it with sudo:  curl -fsSL https://raw.githubusercontent.com/veevardhan/strato-public/main/install.sh | sudo bash"
[ "$(uname -s)" = Linux ] && command -v apt-get >/dev/null || die "Strato installs on Ubuntu"
[ "$(uname -m)" = x86_64 ] || die "this machine is $(uname -m); Strato needs x86_64 (the IB Gateway is x64 only)"
command -v curl >/dev/null || die "needs curl (apt-get install curl)"

printf '\n%sStrato installer%s\n\n' "$C_B" "$C_0"
KEY=${STRATO_INSTALL_KEY:-}
if [ -z "$KEY" ]; then
  [ -r /dev/tty ] || die "no terminal to ask for the install key; set STRATO_INSTALL_KEY"
  read -r -p "Install key (SIK-XXXX-XXXX-XXXX-XXXX-XXXX): " KEY < /dev/tty
fi
KEY=$(tr -d '[:space:]' <<< "$KEY" | tr 'a-z' 'A-Z')
grep -Eq '^SIK(-[A-Z2-7]{4}){5}$' <<< "$KEY" || die "that is not a Strato install key (SIK- and five groups of four letters and digits)"

echo
step "Docker"
# apt quietly: no needrestart scan ("Scanning processes...") in the middle of the install
apt_install() { env DEBIAN_FRONTEND=noninteractive NEEDRESTART_SUSPEND=1 NEEDRESTART_MODE=a apt-get "$@"; }
if command -v docker >/dev/null; then
  ok "already installed"
else
  docker_install() { apt_install update -qq && apt_install install -y -qq docker.io; }
  run_long "installing" docker_install || die_log "Docker could not be installed (is apt busy, or the network down?)"
  ok "installed"
fi
systemctl enable --now docker >/dev/null 2>&1 || true
command -v python3 >/dev/null || apt_install install -y -qq python3 >>"$LOG" 2>&1

WORK=$(mktemp -d /tmp/strato-install.XXXXXX)
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT

# ------------------------------------------------------------------------------------- activation with Strato Admin
# What leaves this machine is a hash of its machine id, never the id itself (backend/licence.py machine_hash)
mid=$(tr -d '[:space:]' < "${STRATO_MACHINE_ID_FILE:-/etc/machine-id}" 2>/dev/null | tr 'A-F' 'a-f')
grep -Eq '^[0-9a-f]{32}$' <<< "$mid" || die "this machine has no machine id (/etc/machine-id); run systemd-machine-id-setup"
MACHINE=$(printf 'strato-machine\n%s' "$mid" | sha256sum | cut -d' ' -f1)
step "Install key"
code=$(curl -sS -m 30 -o "$WORK/activation.json" -w '%{http_code}' -H 'Content-Type: application/json' -H 'User-Agent: strato-install' \
  --data "{\"install_key\":\"$KEY\",\"machine\":\"$MACHINE\"}" "$ADMIN_URL/strato-admin/activate") \
  || die "could not reach Strato Admin at $ADMIN_URL (no internet, or it is down); try again in a few minutes"
if [ "$code" != 200 ]; then
  why=$(python3 -c 'import json, sys; print(str(json.load(open(sys.argv[1])).get("detail") or ""))' "$WORK/activation.json" 2>/dev/null || true)
  die "Strato Admin refused the install key: ${why:-HTTP $code}"
fi
# The answer, one checked value per line: domain, server code, update secret, image, Strato Admin's address, licence,
# client, licence end
python3 - "$WORK/activation.json" > "$WORK/activation.txt" <<'PY' || die "Strato Admin's answer was not understood"
import json, re, sys
a = json.load(open(sys.argv[1]))
checks = {"domain": r"^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$", "server": r"^[A-Z2-7]{4}(-[A-Z2-7]{4}){3}$",
          "update_secret": r"^[A-Za-z0-9_-]{20,128}$", "update_image": r"^[a-z0-9.-]+(:[0-9]+)?/[a-z0-9._/-]+:[A-Za-z0-9._-]+$",
          "admin_url": r"^https?://[A-Za-z0-9.-]+(:[0-9]+)?$", "licence": r"^SL1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$"}
for k, rx in checks.items():
    if not re.match(rx, str(a.get(k) or "")):
        sys.exit(f"bad {k}")
client = re.sub(r"[\x00-\x1f]", " ", str(a.get("client") or ""))[:80]
expires = str(a.get("expires") or "")
for v in (a["domain"], a["server"], a["update_secret"], a["update_image"], a["admin_url"], a["licence"], client,
          expires if re.match(r"^\d{4}-\d{2}-\d{2}$", expires) else ""):
    print(v)
PY
{ read -r DOMAIN; read -r SERVER; read -r SECRET; read -r IMAGE; read -r GOT_ADMIN_URL; read -r LICENCE; read -r CLIENT; read -r ENDS; } \
  < "$WORK/activation.txt"
rm -f "$WORK/activation.json" "$WORK/activation.txt"
ends_said="with no end date"; [ -z "$ENDS" ] || ends_said="until $ENDS"
ok "${CLIENT:-this client}, https://$DOMAIN, licence $ends_said"

# ----------------------------------------------------------------------------------------- the installer, from the image
step "Strato download"
REGISTRY=${IMAGE%%/*}
# A machine an earlier run signed in to Tailscale keeps its own DNS (a tailnet's name servers can stop the downloads)
if command -v tailscale >/dev/null && tailscale status --json 2>/dev/null | grep -q '"BackendState": *"Running"'; then
  tailscale set --accept-dns=false >/dev/null 2>&1 || true
fi
# The update access goes on stdin into a throwaway docker config, never onto a command line. Anything but a refusal is
# tried again for about a minute; docker's own words are shown (they never hold the secret)
login_err=""
for try in 1 2 3 4 5 6; do
  if login_err=$(printf '%s\n' "$SECRET" | DOCKER_CONFIG="$WORK/dc" docker login "$REGISTRY" -u "$SERVER" --password-stdin 2>&1 >/dev/null); then
    login_err=""; break
  fi
  login_err=${login_err:-docker login failed}
  grep -qiE 'unauthorized|denied|401' <<< "$login_err" && break
  [ "$try" = 6 ] && break
  note "$REGISTRY did not answer (try $try of 6); trying again in $((try * ${STRATO_RETRY_WAIT_S:-5})) s"
  sleep $((try * ${STRATO_RETRY_WAIT_S:-5}))
done
[ -z "$login_err" ] || die "could not sign in to $REGISTRY just after activating; run this again in a few minutes (the same install key works again on this machine). docker said: $(tail -n 1 <<< "$login_err")"
run_long "downloading" env DOCKER_CONFIG="$WORK/dc" docker pull --quiet "$IMAGE" \
  || die_log "could not download Strato ($IMAGE); Strato Admin may have no GitHub key yet"
DOCKER_CONFIG="$WORK/dc" docker logout "$REGISTRY" >/dev/null 2>&1 || true
rm -rf "$WORK/dc"
docker run --rm --entrypoint cat "$IMAGE" "$INSTALLER" > "$WORK/strato-new-host.sh" 2>/dev/null && [ -s "$WORK/strato-new-host.sh" ] \
  || die "this Strato version carries no installer"
ok "version $(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$IMAGE" 2>/dev/null | sed -n 's/^STRATO_GIT_SHA=\(.\{12\}\).*/\1/p')"

echo   # its questions follow
export STRATO_PULL_TOKEN="$SECRET" STRATO_PULL_USER="$SERVER" STRATO_UPDATE_IMAGE="$IMAGE" \
  STRATO_LICENCE="$LICENCE" STRATO_ADMIN_URL="$GOT_ADMIN_URL" STRATO_SERVER_CODE="$SERVER" STRATO_CLIENT="$CLIENT" \
  STRATO_LICENCE_ENDS="$ENDS" STRATO_DOMAIN_FIXED="$DOMAIN" STRATO_STEP="$STEP" STRATO_STEPS="$STEPS" STRATO_T0 \
  STRATO_INSTALL_LOG="$LOG"
bash "$WORK/strato-new-host.sh" --domain "$DOMAIN" "$@"
