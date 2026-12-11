#!/bin/bash
#
# The master project's name: a readable, canonical form of the full host path
# the repository is cloned at, `/` turned into `-`, e.g.
#
#   /home/ana/src/billing-workspace  ->  home-ana-src-billing-workspace
#
# It names everything that belongs to one master project and must not be
# shared with another clone on the same host: the Docker volumes for Claude's
# state and for credentials, and the host's per-master allowlist folder.
#
# Sourced on the host by initialize.sh, egress-proxy/smoke-test.sh and
# host-setup/seed-credentials.sh, so all three agree on the name.

master_name() {   # master_name /full/host/path
    printf '%s' "$1" \
        | sed -e 's#[\\/:]#-#g' \
              -e 's/[^A-Za-z0-9_.-]/-/g' \
              -e 's/--*/-/g' \
              -e 's/^[-_.]*//' \
              -e 's/-$//'
}
