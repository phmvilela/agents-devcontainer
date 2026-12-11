#!/bin/bash
#
# The master project's name. By default, a canonical form of the full host
# path the repository is cloned at, `/` turned into `-`, e.g.
#
#   /home/ana/src/billing-workspace  ->  home-ana-src-billing-workspace
#
# A `master_name.txt` at the clone's root overrides it: its first line, put
# through the same canonical form (`Billing team` -> `Billing-team`). The file
# is git-ignored, because the name belongs to one clone. Two clones that give
# the same name share everything below.
#
# It names everything that belongs to one master project and must not be
# shared with another clone on the same host: the Docker volumes for Claude's
# state and for credentials, and the host's per-master allowlist folder.
# Changing it later starts over with new, empty volumes and folder; the old
# ones stay under the old name.
#
# Sourced on the host by initialize.sh, egress-proxy/smoke-test.sh and
# host-setup/seed-credentials.sh, so all three agree on the name.

canonical_name() {   # canonical_name TEXT
    printf '%s' "$1" \
        | sed -e 's#[\\/:]#-#g' \
              -e 's/[^A-Za-z0-9_.-]/-/g' \
              -e 's/--*/-/g' \
              -e 's/^[-_.]*//' \
              -e 's/-$//'
}

master_name() {   # master_name /full/host/path
    local name=""
    if [ -r "$1/master_name.txt" ]; then
        name="$(canonical_name "$(head -n1 "$1/master_name.txt")")"
    fi
    [ -n "$name" ] || name="$(canonical_name "$1")"
    printf '%s' "$name"
}
