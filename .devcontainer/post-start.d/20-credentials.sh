#!/bin/bash
#
# post-start step: wire this master project's credentials volume into the
# places the tools look.
#
# The volume (docker-compose.yml) is mounted at ~/.credentials and survives a
# rebuild. Each tool's usual location becomes a link into it, so the tools need
# no special settings and every login made inside the container persists:
#
#   ~/.azure            -> ~/.credentials/azure     az
#   ~/.aws              -> ~/.credentials/aws       aws
#   ~/.config/gcloud    -> ~/.credentials/gcloud    gcloud
#   ~/.kube             -> ~/.credentials/kube      kubectl
#   ~/.config/gh        -> ~/.credentials/gh        gh, and git over HTTPS to GitHub
#   ~/.ssh              -> ~/.credentials/ssh       git over SSH, SSH commit signing
#
# Also in the volume, read here:
#   gitconfig        the master's one git identity (name, email, SSH signing),
#                    included from ~/.gitconfig
#   github-token     a GitHub token left by host-setup/seed-credentials.sh: handed
#                    to `gh auth login` once, then deleted
#   env/*.env        exported into every shell (post-create.sh adds the loader)
#
# Two ways to fill it: log in inside the container (gh auth login, az login,
# aws configure sso, gcloud auth login), or copy from the host with
# .devcontainer/host-setup/seed-credentials.sh.
#
# Best-effort: anything missing logs and skips rather than failing the start.

# -u: undefined vars are errors; -o pipefail: catch failures in pipelines.
# NOTE: no -e on purpose -- individual steps degrade gracefully below.
set -uo pipefail

CREDS="$HOME/.credentials"
if [ ! -d "$CREDS" ] || [ ! -w "$CREDS" ]; then
    echo "WARN: $CREDS is missing or not writable; is the credentials volume mounted (docker-compose.yml)?"
    exit 0
fi
chmod 700 "$CREDS"
mkdir -p "$CREDS/env" "$HOME/.config"

# link <path the tool uses> <folder in the volume>
link() {
    local path="$1" target="$CREDS/$2"
    mkdir -p "$target"
    if [ -L "$path" ]; then
        [ "$(readlink "$path")" = "$target" ] && return 0
        rm -f "$path"
    elif [ -e "$path" ]; then
        # Something in the image or an earlier start made a real folder here:
        # keep what it holds, without overwriting what the volume already has.
        cp -an "$path"/. "$target"/ 2>/dev/null || true
        rm -rf "$path"
    fi
    ln -s "$target" "$path"
}
link "$HOME/.azure"         azure
link "$HOME/.aws"           aws
link "$HOME/.config/gcloud" gcloud
link "$HOME/.kube"          kube
link "$HOME/.config/gh"     gh
link "$HOME/.ssh"           ssh
chmod 700 "$CREDS/ssh" "$CREDS/kube"
find "$CREDS/ssh" -maxdepth 1 -type f ! -name '*.pub' ! -name known_hosts ! -name config ! -name allowed_signers \
    -exec chmod 600 {} + 2>/dev/null

# ------------------------------------------------------------------ git
GITCONFIG="$CREDS/gitconfig"
touch "$GITCONFIG"
# The include goes last in ~/.gitconfig, so the master's identity wins over
# anything else written there.
if ! git config --global --get-all include.path 2>/dev/null | grep -qxF "$GITCONFIG"; then
    git config --global --add include.path "$GITCONFIG"
fi

# SSH commit signing: keep the allowed-signers file in step with the key and
# email, so `git log --show-signature` can verify this master's own commits.
signing_key="$(git config --file "$GITCONFIG" --get user.signingkey 2>/dev/null || true)"
email="$(git config --file "$GITCONFIG" --get user.email 2>/dev/null || true)"
if [ "$(git config --file "$GITCONFIG" --get gpg.format 2>/dev/null)" = "ssh" ] \
   && [ -n "$signing_key" ] && [ -f "${signing_key}.pub" ] && [ -n "$email" ]; then
    printf '%s %s\n' "$email" "$(cut -d' ' -f1,2 "${signing_key}.pub")" > "$CREDS/ssh/allowed_signers"
    git config --file "$GITCONFIG" gpg.ssh.allowedSignersFile "$CREDS/ssh/allowed_signers"
fi

# ------------------------------------------------------------------ github
if [ -s "$CREDS/github-token" ]; then
    if gh auth login --with-token < "$CREDS/github-token" >/dev/null 2>&1; then
        rm -f "$CREDS/github-token"
        echo "GitHub: signed gh in with the token from seed-credentials.sh."
    else
        echo "WARN: gh auth login with $CREDS/github-token failed; the file is kept for the next start."
    fi
fi
if gh auth status >/dev/null 2>&1; then
    gh auth setup-git >/dev/null 2>&1 || true
fi

# ------------------------------------------------------------------ summary
have() { [ -n "$(ls -A "$1" 2>/dev/null)" ] && echo "$2" || echo "-"; }
identity="$(git config --file "$GITCONFIG" --get user.name 2>/dev/null) <${email}>"
[ -n "$email" ] || identity="- (not set)"
signing="-"
[ -n "$signing_key" ] && [ -f "$signing_key" ] && signing="SSH key $(ssh-keygen -lf "$signing_key" 2>/dev/null | awk '{print $2}')"
gh_user="$(gh api user --jq .login 2>/dev/null || true)"
envs="$(cd "$CREDS/env" && ls -- *.env 2>/dev/null | tr '\n' ' ')"
cat <<EOF
Credentials for master '${MASTER_NAME:-?}' (volume at $CREDS):
  git identity  $identity
  signing       $signing
  GitHub (gh)   ${gh_user:--}
  azure         $(have "$CREDS/azure" "config present")
  aws           $(have "$CREDS/aws" "config present")
  gcloud        $(have "$CREDS/gcloud" "config present")
  kubeconfig    $( [ -s "$CREDS/kube/config" ] && echo present || echo - )
  env files     ${envs:--}
EOF
