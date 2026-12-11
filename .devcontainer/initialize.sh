#!/bin/bash
#
# initializeCommand -- runs ON THE HOST before the containers are created or
# started, with the master project's full host path as its argument.
#
#   1. Writes .devcontainer/.env, which docker-compose.yml reads:
#        LOCAL_WORKSPACE_FOLDER_BASENAME  where the workspace is mounted
#        MASTER_NAME                      names this master's volumes and its
#                                         allowlist folder (lib/master-name.sh)
#   2. Creates the host's config folders the compose file mounts, so Docker
#      never creates them itself (it would make them root-owned directories):
#        ~/.config/agents-devcontainer/allowed_domains.d/                every master
#        ~/.config/agents-devcontainer/allowed_domains.d/$MASTER_NAME/   this master
#        ~/.config/agents-devcontainer/host_lan_ip
#   3. Refreshes host_lan_ip from $HOST_LAN_IP when the host shell sets it (the
#      WSL2 workaround in host-setup/README.md). Nothing in the container can
#      write that file: it is mounted read-only, which is what keeps the
#      container from allow-listing addresses of its own choosing.
set -euo pipefail

MASTER_PATH="${1:?usage: initialize.sh <master project host path>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/master-name.sh
source "$HERE/lib/master-name.sh"

name="$(master_name "$MASTER_PATH")"
[ -n "$name" ] || { echo "initialize.sh: cannot derive a name from '$MASTER_PATH'" >&2; exit 1; }

cat > "$HERE/.env" <<EOF
LOCAL_WORKSPACE_FOLDER_BASENAME=$(basename "$MASTER_PATH")
MASTER_NAME=$name
EOF

CONFIG="$HOME/.config/agents-devcontainer"
mkdir -p "$CONFIG/allowed_domains.d/$name"
touch "$CONFIG/host_lan_ip"
if [ -n "${HOST_LAN_IP:-}" ]; then
    printf '%s\n' "$HOST_LAN_IP" > "$CONFIG/host_lan_ip"
fi

if ! ls "$CONFIG"/allowed_domains.d/*.list "$CONFIG/allowed_domains.d/$name"/*.list >/dev/null 2>&1; then
    echo "initialize.sh: no allowlist files yet; only the built-in hosts (GitHub, Claude, npm, PyPI, VS Code) will be reachable."
    echo "  Add *.list files to $CONFIG/allowed_domains.d/ (every master) or"
    echo "  $CONFIG/allowed_domains.d/$name/ (this master only)."
fi
echo "initialize.sh: master project '$name'"
