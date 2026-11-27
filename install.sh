#!/usr/bin/env bash
# rea-glm-stack installer: REA + opencode + Ghidra + RE tools + LiteLLM rotator.
# Only input needed: your Dahl API key (or set DAHL_KEY in the environment).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_DIR="${REA_STACK_DIR:-$HOME/.config/rea-glm-stack}"
VENV_DIR="$STACK_DIR/venv"
ENV_FILE="$STACK_DIR/.env"
OPENCODE_CFG="$HOME/.config/opencode/opencode.json"
BASE_URL="https://inference.dahl.global/v1"
PORT=4000
WORKDIR="$HOME/target-binaries"

log()  { printf '\033[1;32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  command -v sudo >/dev/null 2>&1 || die "Run as root or install sudo."
  SUDO="sudo"
fi
command -v apt-get >/dev/null 2>&1 || die "This installer targets Kali/Debian/Ubuntu (apt)."

# ---------------------------------------------------------------- 1. API key
if [ -z "${DAHL_KEY:-}" ]; then
  read -rsp "Paste your Dahl API key (input hidden): " DAHL_KEY; echo
fi
[ -n "$DAHL_KEY" ] || die "No key provided."

code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 \
  -H "Authorization: Bearer $DAHL_KEY" "$BASE_URL/models" || true)
case "$code" in
  200) log "Dahl key accepted." ;;
  401|403) die "Dahl rejected that key (HTTP $code). Check it and re-run." ;;
  *) warn "Could not verify the key (HTTP $code). Continuing anyway." ;;
esac

# ------------------------------------------------------------ 2. apt packages
log "Installing system packages (this can take a while)..."
$SUDO apt-get update -y || warn "apt update had errors."
for pkg in curl jq git unzip tmux openssl python3 python3-venv python3-pip \
           nodejs npm default-jdk binutils rizin radare2 jadx apktool adb ghidra; do
  if dpkg -s "$pkg" >/dev/null 2>&1; then continue; fi
  $SUDO apt-get install -y "$pkg" || warn "Could not install '$pkg' via apt (skipping)."
done

command -v ghidra >/dev/null 2>&1 || \
  warn "Ghidra not found in apt. Download it from https://github.com/NationalSecurityAgency/ghidra/releases and unzip it."

if command -v node >/dev/null 2>&1; then
  major=$(node -p 'process.versions.node.split(".")[0]')
  [ "$major" -ge 20 ] || warn "Node $major is old; opencode/REA may need Node 20+. Consider installing via nvm."
else
  die "Node.js is missing."
fi

# -------------------------------------------------- 3. opencode and REA (npm)
log "Installing opencode and REA from npm..."
$SUDO npm install -g opencode-ai rea-agents
# Fixes "opencode-ai's postinstall script was not run"
node "$(npm root -g)/opencode-ai/postinstall.mjs" >/dev/null 2>&1 || true

# ------------------------------------------- 4. Python venv: LiteLLM + Frida
log "Creating Python venv with LiteLLM, Frida and objection..."
mkdir -p "$STACK_DIR"
python3 -m venv "$VENV_DIR"
"$VENV_DIR/bin/pip" install -q -U pip
"$VENV_DIR/bin/pip" install -q 'litellm[proxy]'
"$VENV_DIR/bin/pip" install -q frida-tools objection \
  || warn "frida-tools/objection failed to install (LiteLLM is fine)."
for b in frida frida-ps frida-trace objection; do
  [ -x "$VENV_DIR/bin/$b" ] && $SUDO ln -sf "$VENV_DIR/bin/$b" "/usr/local/bin/$b"
done

# --------------------------------------------------------- 5. keys and config
if [ -f "$ENV_FILE" ] && grep -q '^LITELLM_MASTER_KEY=' "$ENV_FILE"; then
  LITELLM_MASTER_KEY=$(grep '^LITELLM_MASTER_KEY=' "$ENV_FILE" | cut -d= -f2-)
else
  LITELLM_MASTER_KEY="sk-$(openssl rand -hex 32)"
fi
( umask 077
  printf 'DAHL_KEY=%s\nLITELLM_MASTER_KEY=%s\n' "$DAHL_KEY" "$LITELLM_MASTER_KEY" > "$ENV_FILE" )
chmod 600 "$ENV_FILE"
cp "$REPO_DIR/templates/litellm.config.yaml" "$STACK_DIR/litellm.config.yaml"
log "Wrote $ENV_FILE (mode 600) and LiteLLM config."

# ------------------------------------------------------ 6. opencode config
mkdir -p "$(dirname "$OPENCODE_CFG")"
existing='{}'
if [ -f "$OPENCODE_CFG" ]; then
  cp "$OPENCODE_CFG" "$OPENCODE_CFG.bak.$(date +%s)"
  if jq empty "$OPENCODE_CFG" >/dev/null 2>&1; then existing=$(cat "$OPENCODE_CFG"); else
    warn "Existing opencode.json is not valid JSON; replacing it (backup kept)."; fi
fi
tmp=$(mktemp)
jq --arg dahl "$DAHL_KEY" --arg mk "$LITELLM_MASTER_KEY" \
   --arg base "$BASE_URL" --arg local "http://127.0.0.1:$PORT/v1" '
  .["$schema"] = "https://opencode.ai/config.json"
  | .model = "local/rotator"
  | .provider.dahl = {
      npm: "@ai-sdk/openai-compatible", name: "Dahl",
      options: { baseURL: $base, apiKey: $dahl },
      models: {
        "zai-org/GLM-5.3-Flash": { name: "GLM-5.3-Flash" },
        "deepseek-ai/DeepSeek-V4-Flash-0731": { name: "DeepSeek V4 Flash" },
        "MiniMaxAI/MiniMax-M2.7": { name: "MiniMax M2.7" }
      } }
  | .provider.local = {
      npm: "@ai-sdk/openai-compatible", name: "Rotator",
      options: { baseURL: $local, apiKey: $mk },
      models: { rotator: { name: "Rotator (GLM/DeepSeek/MiniMax)" } } }
  | .mcp.rea = { type: "local", command: ["npx", "-y", "rea-agents@latest", "mcp"] }
' <<<"$existing" > "$tmp"
mv "$tmp" "$OPENCODE_CFG"; chmod 600 "$OPENCODE_CFG"
log "Wrote $OPENCODE_CFG"

# ---------------------------------------------------- 7. launcher + workspace
$SUDO install -m 0755 "$REPO_DIR/bin/rea-stack" /usr/local/bin/rea-stack
mkdir -p "$WORKDIR"

log "Starting the LiteLLM rotator and running checks..."
REA_STACK_DIR="$STACK_DIR" rea-stack start || warn "Proxy did not start; run 'rea-stack start' and check $STACK_DIR/litellm.log"
REA_STACK_DIR="$STACK_DIR" rea-stack doctor || true

cat <<MSG

Done. Next:
  cd $WORKDIR      # put your APK / binary here
  rea-stack run    # starts the proxy if needed, then opens opencode on local/rotator

Other commands: rea-stack start | stop | status | doctor
MSG
