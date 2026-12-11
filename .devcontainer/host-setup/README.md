# host-setup

Scripts that run **on the host**, not in the dev container.

## `seed-credentials.sh` — give a master project its credentials

Every master project (one clone of this repository, with its repositories
under `projects/`) has its own credentials volume, `<master name>-credentials`,
mounted in the dev container at `~/.credentials`. The master name is the
first line of `master_name.txt` at the clone's root, else the clone's full
host path with `/` turned into `-` (`../lib/master-name.sh`); the dev
container prints it when it starts. `post-start.d/20-credentials.sh`
links each tool's usual folder into the volume, so a login made inside the
container persists across rebuilds, and two masters never see each other's
credentials.

Two ways to fill it, which mix freely:

- **Log in inside the container**: `gh auth login`, `az login`,
  `aws configure sso`, `gcloud auth login`. The hosts each one needs must be
  on the allowlist (`../egress-proxy/examples/`).
- **Copy from the host** with this script:

```bash
cd <master clone>/.devcontainer/host-setup

# One git identity for every repository in this master, and SSH commit signing
# with a new key (prints the public key to add to GitHub as a signing key):
./seed-credentials.sh --git-identity "Ana Example <ana@example.com>" --new-ssh-signing-key

# A GitHub token for gh and git over HTTPS (from $GH_TOKEN, or pasted):
./seed-credentials.sh --github-token

# Cloud CLIs, a kubeconfig, env files exported into every shell:
./seed-credentials.sh --azure --aws --gcloud
./seed-credentials.sh --kubeconfig ./viewer.kubeconfig --env ~/billing-azure.env

# What the volume holds:
./seed-credentials.sh --list
```

`--master <clone>` seeds another master from here. Run the script without
options for the full list.

Copying a host CLI folder (`--azure`, `--aws`, `--gcloud`) hands the container,
and Claude, everything that login can do. Prefer a scoped identity: a service
principal or SSO role logged in inside the container, or an `--env` file for
one.

### SSH commit signing

Commits are signed with an SSH key kept in the volume (`gpg.format=ssh`), with
no passphrase because signing in the container is headless. For GitHub to
show them as *Verified*:

1. add the public key printed by `--new-ssh-signing-key` to your GitHub account
   as a **Signing Key** (Settings → SSH and GPG keys → New SSH key → Key type),
   or `gh ssh-key add --type signing <file>.pub`;
2. use a commit email that is a verified address on that account.

### VS Code settings that would leak the host's git identity

VS Code copies the host's `~/.gitconfig` into the container and wires git to
the host's credential helper unless told not to. Both defeat one identity per
master (the host's SSH agent is cut off by `devcontainer.json` itself). In
the host's VS Code **user** settings:

```json
"dev.containers.copyGitConfig": false,
"dev.containers.gitCredentialHelperConfigLocation": "none"
```

## `setup-portproxy.ps1` / `refresh-wsl-portproxy.ps1` — WSL2 loopback-forwarding workaround

**Only needed if `curl http://host.docker.internal:<port>` (or `localhost`
from a native Windows process) hangs after completing its TCP handshake but
never receives data**, while the same request from *inside* WSL2 works fine.
That's the signature of a WSL2 bug where Windows<->WSL2 **IPv4** loopback
forwarding gets stuck (IPv6 loopback keeps working). It breaks Docker
Desktop's `host.docker.internal` gateway too, since Docker Desktop's proxy
also relays through Windows' IPv4 loopback. Restarting the `hns` service,
cycling the `vEthernet (WSL)` adapter, `wsl --update`, and even a full reboot
did not clear it on the machine this was first diagnosed on.

### What it does

Routes around the broken loopback hop instead of trying to fix it:

```
container --> host-lan-workaround:<port>  (Windows' real LAN IP, allow-listed
              by .devcontainer/host-lan-access-init.sh, see there for the
              container-side half)
          --> netsh interface portproxy   (Windows' real LAN IP -> WSL2 VM's
                                            real IP, both non-loopback, both
                                            still work when the loopback layer
                                            doesn't)
          --> the WSL2 VM's real IP, e.g. `kubectl port-forward --address 0.0.0.0`
```

- `refresh-wsl-portproxy.ps1` re-detects the WSL2 VM's current IP (it changes
  on every `wsl --shutdown` / restart) and rewrites the `netsh portproxy`
  mapping. Safe to re-run anytime.
- `setup-portproxy.ps1` is the one-time bootstrap: opens the firewall for the
  listen port(s) and registers a Scheduled Task that runs
  `refresh-wsl-portproxy.ps1` at every Windows logon, so the mapping
  self-heals without you thinking about it.

### Usage — from your WSL2 terminal (recommended)

`bootstrap-portproxy.sh` and `refresh-portproxy.sh` are thin WSL-side wrappers
around the two `.ps1` scripts, using `powershell.exe` interop so you never
have to manually open an elevated PowerShell window:

```bash
cd .devcontainer/host-setup
./bootstrap-portproxy.sh 8081:8080   # <Windows listen port>:<WSL port>, as many as needed;
                                     # accept the single UAC prompt it triggers
```

Re-run it with other ports to change the mapping. The ports are the host's,
shared by every master project open on it.

If you `wsl --shutdown` mid-session (the WSL2 VM's IP changes), refresh
without logging out of Windows — this one needs no UAC prompt, since it just
tells the already-elevated scheduled task (registered by the bootstrap step)
to run now:

```bash
./refresh-portproxy.sh
```

### Usage — directly, in an elevated/Administrator PowerShell

Equivalent to the above, if you'd rather run the `.ps1` files yourself:

```powershell
cd .devcontainer\host-setup
.\setup-portproxy.ps1 -Ports "8081:8080"   # one-time; re-running is safe
```

```powershell
.\refresh-wsl-portproxy.ps1 -Ports "8081:8080"
# or, from a non-elevated prompt, once the scheduled task exists:
Start-ScheduledTask -TaskName agents-devcontainer-wsl-portproxy-refresh
```

### Usage (on WSL2 / in the devcontainer)

Add this to your WSL shell profile (`~/.bashrc` / `~/.zshrc`) — it re-detects
your host's real LAN IPv4 address fresh every time a shell starts (via
`powershell.exe` interop), so it self-heals across Wi-Fi networks instead of
going stale like a hardcoded IP would:

```bash
export HOST_LAN_IP="$(powershell.exe -NoProfile -Command '(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" -and (Get-NetAdapter -InterfaceIndex $_.InterfaceIndex -ErrorAction SilentlyContinue).Status -eq "Up" -and (Get-NetAdapter -InterfaceIndex $_.InterfaceIndex -ErrorAction SilentlyContinue).InterfaceDescription -notmatch "WSL|Docker|Hyper-V|Loopback" } | Select-Object -First 1).IPAddress' 2>/dev/null | tr -d '\r\n')"
```

This is the same adapter-filtering heuristic as `Get-HostLanIP` in
`refresh-wsl-portproxy.ps1` (real, up, non-virtual, non-loopback adapter) —
intentionally duplicated here rather than shelled out to that file, since a
portable one-liner can't assume where in your WSL filesystem this repo is
checked out. **If you change the filtering logic in one place, update the
other.**

Each new WSL shell pays one `powershell.exe` startup (roughly half a second)
for this. If that's annoying, cache it instead — e.g. compute once into
`~/.cache/host_lan_ip` guarded by a mtime check, or just fall back to a static
`export HOST_LAN_IP=192.168.1.23` and accept re-editing it when it goes stale.

Reopen the devcontainer. Its `initializeCommand` (`../initialize.sh`, on the
host) writes the address to `~/.config/agents-devcontainer/host_lan_ip`, which
the container mounts read-only; `post-start.d/30-host-lan-access.sh`
allow-lists it and aliases it to the hostname `host-lan-workaround`. The
container cannot choose the address itself: a value it could set would let it
allow-list any host. To set it without the profile line, write the address
into that file. From inside the container:

```
curl http://host-lan-workaround:8081/...
```

reaches whatever port 8081 is mapped to inside WSL2 (`8080` in the example
above).

**If a future WSL2/Docker Desktop update fixes the underlying loopback bug**,
this whole workaround (all four scripts here --
`{setup,refresh-wsl}-portproxy.ps1` and `{bootstrap,refresh}-portproxy.sh` --
plus `host-lan-access-init.sh`, `post-start.d/30-host-lan-access.sh`, and the
`host_lan_ip` file) can just be deleted — nothing else in the devcontainer
depends on it.

## Security notes

- The credentials volume holds live secrets: tokens, keys, cloud logins.
  Everything in the dev container can read it, Claude included; that is what
  it is for. Scope what goes in accordingly.
- Remove a master's credentials with `docker volume rm <master name>-credentials`
  (with its dev container stopped).
