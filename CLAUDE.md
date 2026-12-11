# CLAUDE.md

You are running inside **agents-devcontainer**: a dev container with a
deny-by-default network, shared by the independent repositories under
`projects/`. This file is about the container. Each project's own
`CLAUDE.md` governs work inside that project. Humans' setup guide:
`README.md`.

## The layout

- **The master project** is this clone: the repository at the workspace root,
  which holds only the container (`.devcontainer/`) and these docs. Claude
  starts here, at the root, whichever project the work is in.
- **`projects/<name>/`** are independent git repositories with their own
  remotes, history and conventions; the master repository ignores them. Never
  make one project depend on another or on the container. Run git inside the
  project the change belongs to (`git -C projects/<name> ...`), and never
  commit project work to the master repository or the reverse.
- **Memory is per master project**, not per project: everything you save is
  seen in sessions about any project here. Name the project in each memory
  about a project, and keep facts about the container apart from facts about a
  project.

## What you cannot do, and what to do instead

- **No root.** `sudo` runs only the two firewall scripts. `apt` is
  unavailable. Install without root: see the next section.
- **No changes to the network.** HTTPS leaves only through the egress proxy,
  and only to listed hostnames; everything else is dropped. The allowlist lives
  on the host, mounted read-only. When something is blocked (a 403 from the
  proxy, `CONNECT tunnel failed`, a connection refused or timing out), do not
  look for another way out. Tell the user the exact hostname(s), and that
  they go in a `*.list` file on the host:
  - `~/.config/agents-devcontainer/allowed_domains.d/<master name>/` for this
    master only (`$MASTER_NAME` holds the name), or the folder above it for
    every master on the host;
  - then, on the host, `docker exec <egress-proxy container> entrypoint.sh reload`.
    An address range or a `direct:` host (non-HTTPS: Postgres, SSH) needs a
    dev container restart instead.
  Syntax and examples: `.devcontainer/egress-proxy/README.md` and
  `.devcontainer/egress-proxy/examples/`.
- **Never re-run `firewall-init.sh`** in a session: it resets the rules and
  cuts the session's own connection.
- **Do not edit `.devcontainer/` to get around a limit.** The user rebuilds
  from it; changes there are for the user to ask for and review.

## "Set up my environment for projects/X"

When asked to set up one or more projects:

1. Read the project's `README.md`, `CLAUDE.md` and build files
   (`pyproject.toml`, `requirements*.txt`, `package.json`, `go.mod`,
   `Makefile`, CI workflows) to learn its toolchain and how it runs its tests.
   If the project ships its own set-up script, use it.
2. Install without root, **inside the project folder** where you can, so it
   survives a rebuild and stays out of other projects' way, and git-ignored by
   the project's own rules:
   - Python: a virtualenv in the project (`python -m venv .venv`);
   - Node: `npm ci` / `npm install` in the project;
   - binaries and tarballs: the folder the project's conventions give for local
     artefacts, else `~/.local/bin` (on `PATH`; lost on rebuild).
   Prefer released binaries and wheels over source builds, and check
   published checksums when there are any.
3. Run the project's tests or a smoke check to show it works.
4. Report what you installed and where, what you could not (a blocked host:
   name it, as above; a missing credential: say which), and what the user
   must do. Repeat for each project asked for.

What persists across a rebuild: the workspace (every project folder),
`~/.claude` and `~/.credentials`. What does not: anything else in the home
directory (`~/.local`, user-site pip packages), and the image.

## Credentials

One set per master project, on the credentials volume at `~/.credentials`
(`.devcontainer/post-start.d/20-credentials.sh`). The tools find them in their
usual places: `~/.azure`, `~/.aws`, `~/.config/gcloud`, `~/.kube`,
`~/.config/gh`, `~/.ssh` all link into it. `~/.credentials/env/*.env` is
exported into every shell. The Azure, AWS and Google Cloud CLIs, `gh` and
`kubectl` are installed in the image.

There is **one git identity for the whole master**
(`~/.credentials/gitconfig`): every repository under `projects/` commits as it,
signed with an SSH key. Do not set a per-repository `user.name`,
`user.email` or signing key.

If a credential is missing, say which and how the user provides it: a login
inside the container (`gh auth login`, `az login`, `aws configure sso`,
`gcloud auth login`), or `.devcontainer/host-setup/seed-credentials.sh` on the
host. Never ask the user to paste a secret into the conversation.
