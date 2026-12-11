#!/bin/bash
#
# post-create lifecycle hook -- runs once, when the container is created.
#
# Shell set-up only. Claude Code's state and login live on the master
# project's Claude volume (docker-compose.yml), so nothing about the account is
# written here: each master signs in once with /login and stays signed in
# across rebuilds.

# --- Robustness Settings ---
# -e: Exit immediately if a command fails
# -u: Treat unset variables as an error
# -o pipefail: Pipeline exit code is the code of the last command to fail
set -euo pipefail

echo "--- Configuring shells ---"

for rcfile in ~/.bashrc ~/.zshrc; do
    [ -f "$rcfile" ] || continue
    if ! grep -q "alias superclaude=" "$rcfile"; then
        echo "alias superclaude='claude --dangerously-skip-permissions'" >> "$rcfile"
    fi
done

# Export the master's env files (~/.credentials/env/*.env, on the credentials
# volume) into every interactive shell -- and so into Claude Code's Bash tool,
# which starts from the same shell configuration. One loop per shell: zsh needs
# (N) to let an empty folder match nothing instead of failing.
marker="# agents-devcontainer: credentials env files"
if [ -f ~/.bashrc ] && ! grep -qF "$marker" ~/.bashrc; then
    cat >> ~/.bashrc <<'EOF'
# agents-devcontainer: credentials env files
for _f in "$HOME"/.credentials/env/*.env; do [ -r "$_f" ] && { set -a; . "$_f"; set +a; }; done; unset _f
EOF
fi
if [ -f ~/.zshrc ] && ! grep -qF "$marker" ~/.zshrc; then
    cat >> ~/.zshrc <<'EOF'
# agents-devcontainer: credentials env files
for _f in "$HOME"/.credentials/env/*.env(N); do [ -r "$_f" ] && { set -a; . "$_f"; set +a; }; done; unset _f
EOF
fi

echo "Claude config home: ${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
echo "--- All systems go! ---"
