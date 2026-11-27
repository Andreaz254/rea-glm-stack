# rea-glm-stack

One-command setup for AI-assisted reverse engineering on Kali/Debian/Ubuntu:

- **[REA](https://github.com/morluto/rea)** (`rea-agents`), the reverse-engineering MCP server
- **opencode**, the terminal agent that talks to GLM and REA
- **Ghidra, jadx, apktool, Rizin/radare2, binutils, adb, Frida, objection**, the free analysis tools
- **GLM-5.3-Flash** via `inference.dahl.global`, plus a local **LiteLLM rotator** that falls back to DeepSeek-V4-Flash and MiniMax-M2.7 when GLM reports "at concurrency capacity"

The only thing you provide is your Dahl API key.

## Install

```bash
git clone https://github.com/<you>/rea-glm-stack.git
cd rea-glm-stack
sudo ./install.sh        # or run as root; it prompts for your Dahl key (hidden)
```

Non-interactive: `DAHL_KEY=... ./install.sh`

## Use

```bash
cd ~/target-binaries     # put your APK / binary here
rea-stack run            # starts the proxy if needed, opens opencode on local/rotator
```

Inside opencode, run `/mcp` to confirm `rea` is connected, then try:

```text
Analyze app.apk with REA. Decompile it, map the main features, and
reconstruct the source for the login and networking code, with evidence.
```

| Command | What it does |
|---|---|
| `rea-stack start` / `stop` / `status` | manage the LiteLLM proxy (runs in tmux session `rea-litellm`) |
| `rea-stack doctor` | checks tools, Dahl key, proxy, tool calling and opencode config |
| `rea-stack run [dir]` | start proxy, `cd` to dir, launch opencode |

Detach tmux with `Ctrl+b d`, reattach with `tmux attach -t rea-litellm`.

## Where things live

| Path | Contents |
|---|---|
| `~/.config/rea-glm-stack/.env` | Dahl key + generated LiteLLM master key (mode 600) |
| `~/.config/rea-glm-stack/litellm.config.yaml` | rotator config (edit models/retries here) |
| `~/.config/opencode/opencode.json` | merged by the installer; a timestamped backup is kept |

## Notes and limits

- **Untested against every distro.** Built for Kali. Some apt packages (ghidra, jadx, rizin) may be missing on other distros; the installer warns and continues.
- **REA MCP command:** the installer registers REA as `npx -y rea-agents@latest mcp`. If `/mcp` shows it failed, run `npx rea-agents setup` (it writes the correct entry) or check the REA docs.
- **Tool calling matters.** REA needs function calls. `rea-stack doctor` tests this. If one model is flaky, remove it from `litellm.config.yaml` and `rea-stack stop && rea-stack start`.
- **Decompiled output is an approximation,** not the original source, especially with obfuscation (R8/ProGuard, native code).
- **Only analyze software you own or are authorized to analyze,** and respect its license.
- **Secrets:** keys are stored in `.env` and `opencode.json` with mode 600. Never commit them. `.gitignore` excludes `.env`. If you paste logs publicly, strip keys first.
- The proxy binds to `127.0.0.1` only and requires the master key.

## Uninstall

```bash
./uninstall.sh
```
