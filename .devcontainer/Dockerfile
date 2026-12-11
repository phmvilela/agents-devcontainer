FROM mcr.microsoft.com/devcontainers/python:3.11-bookworm

# Copy and set up firewall + host-LAN-access (WSL loopback workaround) scripts
# The file cannot be called init-firewall.sh if you're using claude code feature as it writes over it
COPY firewall-init.sh /usr/local/bin/
COPY host-lan-access-init.sh /usr/local/bin/

USER root

# Firewall tooling required by firewall-init.sh. These used to arrive with the
# ghcr.io/anthropics/devcontainer-features/claude-code feature; since Claude
# Code is now installed directly below (to pin its version), they have to be
# installed explicitly or post-start fails with "iptables: command not found".
#   iptables  -- iptables / iptables-save
#   ipset     -- the allowed-domains set
#   dnsutils  -- dig, to resolve `direct:` hosts
#   aggregate -- collapses the GitHub meta CIDR list
# And for the rest of the image:
#   openssh-client -- git over SSH, and ssh-keygen for SSH commit signing
#   unzip          -- the AWS CLI installer
#   gnupg, curl    -- adding the cloud CLIs' apt repositories below
RUN apt-get update && \
  apt-get install -y --no-install-recommends iptables ipset dnsutils aggregate openssh-client unzip \
    ca-certificates curl gnupg && \
  rm -rf /var/lib/apt/lists/*

# Overwrite vscode sudoers file to restrict what the vscode user can do. No
# environment is passed through: both scripts read their input from files the
# container cannot write (see host-lan-access-init.sh).
RUN chmod +x /usr/local/bin/firewall-init.sh /usr/local/bin/host-lan-access-init.sh && \
  { \
    echo "vscode ALL=(root) NOPASSWD: /usr/local/bin/firewall-init.sh"; \
    echo "vscode ALL=(root) NOPASSWD: /usr/local/bin/host-lan-access-init.sh"; \
  } > /etc/sudoers.d/vscode && \
  chmod 0440 /etc/sudoers.d/vscode

ARG KUBECTL_VERSION=v1.33.4
RUN arch="$(dpkg --print-architecture)" && \
  curl -fsSL "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${arch}/kubectl" \
    -o /usr/local/bin/kubectl && \
  chmod 0755 /usr/local/bin/kubectl && \
  kubectl version --client

# The three cloud CLIs. Their credentials live in the master project's
# credentials volume, not in the image (post-start.d/20-credentials.sh). Each
# can be left out with a build argument (docker-compose.yml).
ARG INSTALL_AZURE_CLI=true
ARG INSTALL_AWS_CLI=true
ARG INSTALL_GCLOUD_CLI=true
RUN install -m 0755 -d /etc/apt/keyrings && \
  arch="$(dpkg --print-architecture)" && \
  if [ "$INSTALL_AZURE_CLI" = "true" ]; then \
    curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor -o /etc/apt/keyrings/microsoft.gpg && \
    echo "deb [arch=${arch} signed-by=/etc/apt/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/azure-cli/ bookworm main" \
      > /etc/apt/sources.list.d/azure-cli.list; \
  fi && \
  if [ "$INSTALL_GCLOUD_CLI" = "true" ]; then \
    curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg | gpg --dearmor -o /etc/apt/keyrings/cloud.google.gpg && \
    echo "deb [signed-by=/etc/apt/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" \
      > /etc/apt/sources.list.d/google-cloud-sdk.list; \
  fi && \
  pkgs="" && \
  if [ "$INSTALL_AZURE_CLI" = "true" ]; then pkgs="$pkgs azure-cli"; fi && \
  if [ "$INSTALL_GCLOUD_CLI" = "true" ]; then pkgs="$pkgs google-cloud-cli"; fi && \
  if [ -n "$pkgs" ]; then \
    apt-get update && apt-get install -y --no-install-recommends $pkgs && rm -rf /var/lib/apt/lists/*; \
  fi && \
  if [ "$INSTALL_AWS_CLI" = "true" ]; then \
    tmp="$(mktemp -d)" && \
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o "$tmp/awscliv2.zip" && \
    unzip -q "$tmp/awscliv2.zip" -d "$tmp" && "$tmp/aws/install" && rm -rf "$tmp" && \
    aws --version; \
  fi
# gcloud checks for component updates it cannot apply (apt owns it) and that
# the firewall would block anyway.
ENV CLOUDSDK_COMPONENT_MANAGER_DISABLE_UPDATE_CHECK=1

# Install Node.js (LTS) and pin Claude Code to a specific version. Done here
# instead of via the claude-code devcontainer feature because that feature
# exposes no `version` option and always installs an unpinned latest, so it
# cannot pin a version. The VS Code extension is still added via
# devcontainer.json customizations.
#
# NODE_MAJOR must stay >= 22: @anthropic-ai/claude-code declares
# "engines": { "node": ">=22.0.0" }, and on Node 20 the install only warns
# (npm EBADENGINE) instead of failing, leaving an unsupported runtime.
ARG NODE_MAJOR=22
ARG CLAUDE_CODE_VERSION=2.1.286
RUN apt-get update && apt-get install -y ca-certificates curl gnupg && \
  install -m 0755 -d /etc/apt/keyrings && \
  curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg && \
  chmod a+r /etc/apt/keyrings/nodesource.gpg && \
  echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" > /etc/apt/sources.list.d/nodesource.list && \
  apt-get update && apt-get install -y nodejs && \
  rm -rf /var/lib/apt/lists/* && \
  npm install -g @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION} && \
  claude --version

# Mount points for the master project's two volumes (docker-compose.yml). Each
# directory MUST exist in the image, owned by vscode, before its volume is
# first mounted: Docker seeds a brand-new named volume from whatever is at the
# mount path in the image, ownership included. If the path is missing, the
# volume is created root-owned and vscode cannot write to it.
#
# Note this cannot be repaired later from inside the container -- the sudoers
# file above leaves the vscode user with no general `sudo chown`. If a volume
# ever does end up root-owned, fix it from the host:
#   docker run --rm -v <volume>:/v debian:bookworm-slim chown -R 1000:1000 /v
RUN mkdir -p /home/vscode/.claude /home/vscode/.credentials && \
  chown vscode:vscode /home/vscode/.claude /home/vscode/.credentials && \
  chmod 0700 /home/vscode/.credentials

USER vscode
