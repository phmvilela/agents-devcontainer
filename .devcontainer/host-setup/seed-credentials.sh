#!/bin/bash
#
# seed-credentials.sh -- RUN ON THE HOST: copy credentials from the host into
# one master project's credentials volume (<master name>-credentials), which
# the dev container mounts at ~/.credentials (see post-start.d/20-credentials.sh).
#
#   seed-credentials.sh [--master DIR] OPTION...
#
#   --master DIR               the master project clone (default: the clone
#                              this script is in)
#   --git-identity "Name <email>"
#                              the one git identity for every repo in this master
#   --new-ssh-signing-key      generate an ed25519 key for signing commits, with
#                              no passphrase, and turn SSH signing on; prints the
#                              public key to add to GitHub as a *signing* key
#   --ssh-signing-key FILE     the same with an existing private key (FILE.pub
#                              must sit next to it)
#   --ssh-key FILE             a key for git over SSH, copied to ~/.ssh/ under its
#                              own name (with FILE.pub when present)
#   --github-token             a GitHub token for gh and git over HTTPS, read from
#                              $GH_TOKEN, else from standard input
#   --azure[=DIR]              the Azure CLI's folder (default ~/.azure)
#   --aws[=DIR]                the AWS CLI's folder (default ~/.aws)
#   --gcloud[=DIR]             gcloud's folder (default ~/.config/gcloud)
#   --kubeconfig FILE          becomes ~/.kube/config
#   --env FILE                 copied into ~/.credentials/env/, exported into every
#                              shell; may be given more than once
#   --list                     show what the volume holds (names only)
#
# Copying a host CLI folder hands the container -- and Claude -- whatever that
# login can do. Prefer a scoped identity (a service principal, an SSO role)
# logged in inside the container, or an --env file for one.
#
# Safe while the dev container is running: the links into the volume are live,
# so everything takes effect at once except --github-token, which is picked up
# at the next start (or run .devcontainer/post-start.d/20-credentials.sh).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/master-name.sh
source "$HERE/../lib/master-name.sh"

HELPER_IMAGE="debian:bookworm-slim"
CREDS_IN_CONTAINER="/home/vscode/.credentials"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '%s\n' "$*" >&2; }

master="$(cd "$HERE/../.." && pwd)"
identity="" new_signing=0 signing_key="" github_token=0 kubeconfig="" list=0
azure="" aws="" gcloud=""
ssh_keys=() env_files=()
[ "$#" -gt 0 ] || { sed -n '2,38p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 1; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --master)              master="$(cd "${2:?--master needs a folder}" && pwd)"; shift ;;
        --git-identity)        identity="${2:?--git-identity needs \"Name <email>\"}"; shift ;;
        --new-ssh-signing-key) new_signing=1 ;;
        --ssh-signing-key)     signing_key="${2:?--ssh-signing-key needs a file}"; shift ;;
        --ssh-key)             ssh_keys+=("${2:?--ssh-key needs a file}"); shift ;;
        --github-token)        github_token=1 ;;
        --azure)               azure="$HOME/.azure" ;;
        --azure=*)             azure="${1#*=}" ;;
        --aws)                 aws="$HOME/.aws" ;;
        --aws=*)               aws="${1#*=}" ;;
        --gcloud)              gcloud="$HOME/.config/gcloud" ;;
        --gcloud=*)            gcloud="${1#*=}" ;;
        --kubeconfig)          kubeconfig="${2:?--kubeconfig needs a file}"; shift ;;
        --env)                 env_files+=("${2:?--env needs a file}"); shift ;;
        --list)                list=1 ;;
        *)                     die "unknown option: $1 (run without options for help)" ;;
    esac
    shift
done

command -v docker >/dev/null 2>&1 || die "docker not found -- run this on the host, not in the dev container."
name="$(master_name "$master")"
volume="${name}-credentials"
log "Master project: $master"
log "Volume:         $volume"

if [ "$list" = 1 ]; then
    docker run --rm -v "$volume:/creds:ro" "$HELPER_IMAGE" \
        sh -c 'cd /creds && find . -maxdepth 2 ! -name . | sort'
    exit 0
fi

umask 077
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

# copy_dir <host folder> <folder in the volume>
copy_dir() {
    [ -d "$1" ] || die "no folder at $1"
    mkdir -p "$stage/$2"
    # Logs and caches are not credentials, and gcloud's logs grow large.
    tar -C "$1" --exclude=./logs --exclude=./cache -cf - . | tar -C "$stage/$2" -xf -
    log "  $2/  <- $1"
}
[ -n "$azure" ]  && copy_dir "$azure"  azure
[ -n "$aws" ]    && copy_dir "$aws"    aws
[ -n "$gcloud" ] && copy_dir "$gcloud" gcloud

if [ -n "$kubeconfig" ]; then
    [ -f "$kubeconfig" ] || die "no file at $kubeconfig"
    mkdir -p "$stage/kube" && cp "$kubeconfig" "$stage/kube/config"
    log "  kube/config  <- $kubeconfig"
fi

for f in ${env_files[@]+"${env_files[@]}"}; do
    [ -f "$f" ] || die "no file at $f"
    base="$(basename "$f")"; base="${base%.env}.env"
    mkdir -p "$stage/env" && cp "$f" "$stage/env/$base"
    log "  env/$base  <- $f"
done

for k in ${ssh_keys[@]+"${ssh_keys[@]}"}; do
    [ -f "$k" ] || die "no file at $k"
    mkdir -p "$stage/ssh" && cp "$k" "$stage/ssh/"
    [ -f "$k.pub" ] && cp "$k.pub" "$stage/ssh/"
    log "  ssh/$(basename "$k")  <- $k"
done

if [ "$github_token" = 1 ]; then
    token="${GH_TOKEN:-}"
    if [ -z "$token" ]; then
        log "Paste the GitHub token, then press Enter:"
        IFS= read -rs token
    fi
    [ -n "$token" ] || die "no GitHub token given"
    printf '%s\n' "$token" > "$stage/github-token"
    log "  github-token  (gh signs in with it at the next container start)"
fi

# --- git identity and signing: edits the volume's gitconfig, keeping the rest.
if [ -n "$identity" ] || [ "$new_signing" = 1 ] || [ -n "$signing_key" ]; then
    command -v git >/dev/null 2>&1 || die "git not found on the host"
    gitconfig="$stage/gitconfig"
    docker run --rm -v "$volume:/creds:ro" "$HELPER_IMAGE" cat /creds/gitconfig > "$gitconfig" 2>/dev/null || : > "$gitconfig"
    if [ -n "$identity" ]; then
        [[ "$identity" =~ ^(.+[^[:space:]])[[:space:]]*\<([^>]+)\>$ ]] || die "--git-identity must look like \"Name <email>\""
        git config --file "$gitconfig" user.name "${BASH_REMATCH[1]}"
        git config --file "$gitconfig" user.email "${BASH_REMATCH[2]}"
        log "  gitconfig: ${BASH_REMATCH[1]} <${BASH_REMATCH[2]}>"
    fi
    if [ "$new_signing" = 1 ] || [ -n "$signing_key" ]; then
        mkdir -p "$stage/ssh"
        if [ "$new_signing" = 1 ]; then
            comment="$(git config --file "$gitconfig" --get user.email || echo "$name")"
            ssh-keygen -q -t ed25519 -N '' -C "$comment signing ($name)" -f "$stage/ssh/signing_key"
        else
            [ -f "$signing_key" ] && [ -f "$signing_key.pub" ] || die "need both $signing_key and $signing_key.pub"
            ssh-keygen -y -P '' -f "$signing_key" >/dev/null 2>&1 \
                || log "WARN: $signing_key has a passphrase. Signing in the container is headless and will fail; use a key without one (it lives only in this volume)."
            cp "$signing_key" "$stage/ssh/signing_key"
            cp "$signing_key.pub" "$stage/ssh/signing_key.pub"
        fi
        git config --file "$gitconfig" gpg.format ssh
        git config --file "$gitconfig" user.signingkey "$CREDS_IN_CONTAINER/ssh/signing_key"
        git config --file "$gitconfig" commit.gpgsign true
        git config --file "$gitconfig" tag.gpgsign true
        log "  ssh/signing_key, and SSH commit signing turned on"
    fi
fi

[ -n "$(ls -A "$stage")" ] || die "nothing to copy (run without options for help)"

docker volume create "$volume" >/dev/null
# uid/gid 1000 is the container's vscode user.
tar -C "$stage" -cf - . | docker run --rm -i -v "$volume:/creds" "$HELPER_IMAGE" \
    sh -c 'tar -xf - -C /creds && chown -R 1000:1000 /creds && chmod 700 /creds'
log "Done."

if [ -f "$stage/ssh/signing_key.pub" ]; then
    cat >&2 <<EOF

Add this public key to GitHub as a SIGNING key, or GitHub will show the
commits as unverified (Settings -> SSH and GPG keys -> New SSH key ->
Key type: Signing Key; or: gh ssh-key add --type signing <file>):

$(cat "$stage/ssh/signing_key.pub")

The commit email must also be a verified address on that GitHub account.
EOF
fi
