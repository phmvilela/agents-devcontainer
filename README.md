# agents-devcontainer

A dev container for working with Claude Code on several independent
repositories at once, with:

- **deny-by-default networking**: a firewall drops everything, and HTTPS leaves
  only through an egress proxy that allows listed hostnames. The list lives on
  the host, out of the container's reach;
- **credentials from the host**, for Claude, git and the Azure, AWS and Google
  Cloud CLIs, kept per master project on a Docker volume.

## Master projects

A clone of this repository is a **master project**. Its own repositories go
under `projects/`, each an independent git repository the master ignores:

```
~/src/billing-workspace/          <- a master project (this repository)
├── .devcontainer/
├── CLAUDE.md                     <- tells Claude how the container works
└── projects/
    ├── billing-api/              <- independent repositories
    └── billing-web/
```

Clone it once per master. Each master gets its own name, and with it its own
Claude login and memory, its own credentials, its own git identity and its own
extra allowlist. Masters on one host share the image and the host-wide
allowlist.

The name comes from the clone's full host path with `/` turned into `-`
(`home-ana-src-billing-workspace`). To choose a shorter one, write it on the
first line of `master_name.txt` at the clone's root (git-ignored) before the
first build; `billing` names the volumes `billing-claude` and
`billing-credentials`. Give each clone a different name: two with the same
name share their volumes. Renaming later starts with empty volumes; the old
ones stay under the old name.

## First-time setup on a host

Prerequisites: Docker, `bash` on the host (Linux, macOS, or WSL2 on Windows),
and VS Code with the Dev Containers extension (or the `devcontainer` CLI).

1. **Clone** this repository where you want the master to live, and clone your
   repositories into its `projects/`.
2. **VS Code user settings**, once per host, so the host's own git identity
   and credentials do not leak in:
   ```json
   "dev.containers.copyGitConfig": false,
   "dev.containers.gitCredentialHelperConfigLocation": "none"
   ```
3. **Allowlist.** The built-in list covers GitHub, Claude, npm, PyPI and VS
   Code. Add what your projects need as `*.list` files:
   ```
   ~/.config/agents-devcontainer/allowed_domains.d/*.list                 every master
   ~/.config/agents-devcontainer/allowed_domains.d/<master name>/*.list   one master
   ```
   Format and examples: `.devcontainer/egress-proxy/README.md`,
   `.devcontainer/egress-proxy/examples/`.
4. **Open the folder in the container** (Dev Containers: Reopen in
   Container). The first build takes a while; it prints the master name.
5. **Sign in to Claude** inside the container (`claude`, then `/login`), once
   per master.
6. **Credentials**, from the host:
   ```bash
   .devcontainer/host-setup/seed-credentials.sh \
       --git-identity "Ana Example <ana@example.com>" --new-ssh-signing-key --github-token
   ```
   Add the printed public key to GitHub as a **signing** key. Cloud CLIs: log in
   inside the container, or copy with `--azure`, `--aws`, `--gcloud`. See
   `.devcontainer/host-setup/README.md`.
7. **Ask Claude to set up your projects**: "set up my environment for
   `projects/billing-api` and `projects/billing-web`". It installs what each
   project needs without root, and tells you which hosts to add to the
   allowlist if any are blocked.

## Day to day

- **Allowlist change**: edit the `.list` file on the host, then
  `docker exec <egress-proxy container> entrypoint.sh reload`.
- **What was refused**: `docker logs --tail 50 <egress-proxy container>`.
- **Run Claude without permission prompts**: `superclaude`.
- **A rebuild keeps** the workspace, Claude's state and the credentials;
  tools installed outside the project folders must be set up again.

## Good to know

- The container builds its firewall from `.devcontainer/` in the workspace,
  which Claude can edit. A change only takes effect when you rebuild: review
  `git diff .devcontainer` first.
- DNS is answered for any name, so lookups remain a narrow way out.
- The WSL2 loopback workaround, for Windows hosts where
  `host.docker.internal` hangs: `.devcontainer/host-setup/README.md`.
