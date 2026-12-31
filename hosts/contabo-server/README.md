# Contabo Server Configuration

Services running on a Contabo VPS at `62.84.178.194`, managed entirely with native
NixOS modules (no Docker).

## Architecture Overview

```
Internet (HTTPS on port 443)
         ↓
    Traefik (reverse proxy)      62.84.178.194:80/443
         ↓
    Vikunja (todo app)           127.0.0.1:3456
         ↓
    PostgreSQL 18                /run/postgresql (Unix socket)
```

- **Traefik** (`traefik.nix`) redirects HTTP to HTTPS and manages the Let's Encrypt
  certificates in `/var/lib/traefik/acme.json`. It binds only to the public IP, so
  Tailscale Serve can use port 443 on the tailnet IP.
- **Vikunja** (`vikunja.nix`) listens on loopback only. Its Traefik route is defined
  in the same file. Attachments are stored in `/var/lib/vikunja/files/`.
- **PostgreSQL** (`vikunja.nix`) uses peer authentication: the service user
  `vikunja` maps to the role `vikunja`, so there is no database password. Data is
  stored in `/var/lib/postgresql/18/`.

Versions come from the `nixpkgs` input in `flake.lock`. `nix flake update` therefore
also updates Vikunja, which can migrate its database. Going back to an older version
needs a backup. PostgreSQL is pinned to a major version, because major upgrades need
a manual migration.

## Deployment & Reproducibility

### NixOS Configuration Files

- **`default.nix`** - Main system configuration
  - Boot loader and disk setup (via `disko.nix`)
  - Hardware configuration (via `hardware-configuration.nix`)
  - Networking (static IPv4, DNS, firewall)
  - SSH key management (root login via key only)
  - Secrets management via agenix

- **`disko.nix`** - Storage layout (GPT, BIOS boot partition, root filesystem)

- **`hardware-configuration.nix`** - Auto-generated hardware details

- **`home.nix`** - User configuration for root account

- **`traefik.nix`** - Reverse proxy and certificates

- **`vikunja.nix`** - Vikunja, its database and its route

- **`backup.nix`** - Nightly Vikunja backup

### Secrets Management

Environment variables are encrypted using **agenix** (age encryption) with:
- Server SSH host key
- User SSH keys (at least two, so losing one does not lock you out)

**Encrypted file**: `secrets/contabo-server/apps.env.age`

**Decryption flow**:
1. During `nixos-rebuild switch`, agenix decrypts the encrypted file
2. Secret is written to `/run/agenix/apps.env` with restricted permissions (0600)
3. systemd passes it to the services as `EnvironmentFile`

**Contains**:
- `VIKUNJA_SERVICE_JWTSECRET` - signs Vikunja sessions
- `ACME_EMAIL` - Let's Encrypt account, substituted into the Traefik config

## Deployment Steps

### Initial Setup
```bash
# On the server after OS installation (as the tobias user — root SSH login is disabled):
cd ~/.dotfiles
git pull

# Deploy the system configuration
sudo nixos-rebuild switch --flake .#contabo-server
```

### Updates & Changes

```bash
# Pull latest changes
cd ~/.dotfiles
git pull

# Rebuild and activate new configuration
sudo nixos-rebuild switch --flake .#contabo-server

# Check service status
systemctl status vikunja traefik postgresql

# View logs
journalctl -u vikunja -n 50
journalctl -u traefik -n 50
```

### Editing Secrets

```bash
# Add server SSH key to agenix keying
agenix -e secrets/contabo-server/apps.env.age

# Commit encrypted changes
git add secrets/contabo-server/apps.env.age
git commit -m "chore: update server secrets"
git push

# Deploy on server
cd ~/.dotfiles && git pull && sudo nixos-rebuild switch --flake .#contabo-server
```

### Unlocking the Disk After a Reboot

The root disk is LUKS-encrypted. The initrd runs an SSH server on port 2222 until
the disk is unlocked:

```bash
ssh -t -p 2222 root@62.84.178.194 systemd-tty-ask-password-agent
```

Expected host key: `SHA256:L9jWxiruEv57Q/pQK9TF9ke+Gd/9paiGTR+0ZqLJz1Y`. If SSH
reports a different one, do not enter the passphrase.

The Contabo VNC console shows the same prompt and remains the fallback (US keyboard
layout).

This host key is stored unencrypted in `/boot`, so it is a dedicated key. The
regular host key must never be used here, because it decrypts the agenix secrets.
Encrypted copies of both keys are in `secrets/contabo-server/` for reinstalls, see
the nixos-anywhere section in the top-level `README.md`.

### Tailscale

After a reinstall, enroll the host in the tailnet once:

```bash
sudo tailscale up
```

## Directory Structure

```
/var/lib/
├── postgresql/18/            (database files)
├── traefik/acme.json         (Let's Encrypt certificates, 0600)
├── vikunja/files/            (attachments, symlink into /var/lib/private)
└── vikunja-backup/           (staging directory during a backup)
```

## Networking

### Firewall Rules
- **Port 80** (HTTP) - allowed, redirects to HTTPS via Traefik
- **Port 443** (HTTPS) - allowed, Traefik serves certificates
- **Port 5432** (PostgreSQL) - **NOT exposed**, Vikunja uses the Unix socket

### DNS
- Domain: `todo.tobiornot2b.com` → `62.84.178.194`
- Nameservers: `195.179.224.53`, `209.126.15.53` (Contabo DNS)

## Maintenance

### Monitoring

```bash
# SSH into server (root login is disabled — tobias has passwordless sudo)
ssh tobias@62.84.178.194

# Check system resource usage
htop
iotop

# Check service logs
journalctl -u vikunja -u traefik -u postgresql -f

# Test connectivity to Vikunja
curl https://todo.tobiornot2b.com
```

### Google Drive Backup Prerequisites

Backups go to the personal Google Drive (Google One storage) through rclone.
A Google Cloud project is only needed for the OAuth client; no billing
account is required.

1. Create a project and enable the Google Drive API.
2. Configure the OAuth consent screen: audience **External**, scope
   `https://www.googleapis.com/auth/drive.file`.
3. Publish the app (status **In production**). In "Testing", the token
   expires after 7 days and backups fail.
4. Create an OAuth client of type **Desktop app**. A service account does not
   work, because it cannot use the storage of a personal account.
5. On a machine with a browser, run `nix run nixpkgs#rclone -- config` and
   create a `drive` remote named `gdrive` with that client and scope
   `drive.file`.

With `drive.file`, rclone only sees files created by this OAuth client. Keep
the client: a new one would not see the existing repository.

### Automated Vikunja Backups

`vikunja-backup.timer` runs nightly at 01:00 (Europe/Berlin). It stops
Vikunja briefly, creates a logical PostgreSQL dump plus a copy of the
attachment directory, and sends the staging directory to the encrypted Restic
repository `rclone:gdrive:backups/contabo-server/vikunja`. PostgreSQL's raw
data directory is intentionally not copied. Retention: 7 daily, 4 weekly,
12 monthly, 3 yearly snapshots.

Create the two agenix secrets before deploying:

```bash
cd secrets
agenix -e contabo-server/rclone-gdrive.conf.age < ~/.config/rclone/rclone.conf
rm ~/.config/rclone/rclone.conf
agenix -e contabo-server/restic-password.age
```

`restic-password.age` contains only a long, unique repository password. Keep
an offline recovery copy of that password.

After every run, a Telegram bot reports the result: silently on success, with
sound on failure. If the daily message is missing, the timer did not run or
the server is down. The bot is configured in
`secrets/contabo-server/telegram.env.age`:

```dotenv
TELEGRAM_BOT_TOKEN=...
TELEGRAM_CHAT_ID=...
```

Useful commands on the server:

```bash
sudo systemctl start vikunja-backup.service
systemctl list-timers vikunja-backup.timer
sudo journalctl -u vikunja-backup.service -n 100
```

To inspect or restore the repository, open a root shell with `sudo -i`:

```bash
export RCLONE_CONFIG=/run/agenix/rclone-gdrive.conf
export RESTIC_PASSWORD_FILE=/run/agenix/restic-password
export RESTIC_REPOSITORY=rclone:gdrive:backups/contabo-server/vikunja

restic snapshots
restic check
restic restore latest --tag vikunja --target /root/vikunja-restore
```

The snapshot contains `vikunja.pg.dump` and `files/`. To load the dump into the
database (this replaces all current data):

```bash
systemctl stop vikunja
runuser -u postgres -- dropdb vikunja
runuser -u postgres -- createdb --owner=vikunja vikunja
runuser -u postgres -- pg_restore --no-owner --role=vikunja --exit-on-error \
  --dbname=vikunja < /path/to/vikunja.pg.dump
systemctl start vikunja
```

### Certificate Renewal

Traefik automatically renews Let's Encrypt certificates 30 days before expiration. Certificate status is visible in `/var/lib/traefik/acme.json`. No manual intervention needed.

## Adding a Service

1. Create `<service>.nix` next to `vikunja.nix` and import it in `default.nix`.
   Prefer the native NixOS module.
2. Bind the service to `127.0.0.1` and add its Traefik route in the same file with
   `services.traefik.dynamicConfigOptions.http`.
3. Add secrets with agenix, one file per service.

## Flake Integration

Configuration is integrated into `flake.nix`:

```nix
contabo-server = lib.nixosSystem rec {
  inherit system;
  modules = [
    disko.nixosModules.disko
    agenix.nixosModules.default           # Enables age.secrets
    ./hosts/contabo-server
    { environment.systemPackages = [ agenix.packages.${system}.default ]; }
    home-manager.nixosModules.home-manager
    { home-manager.users.root = import ./hosts/contabo-server/home.nix; }
  ];
};
```

## Troubleshooting

| Issue | Solution |
|-------|----------|
| Service won't start after rebuild | `systemctl status <service>` and `journalctl -u <service> -n 50` |
| Vikunja can't access database | `systemctl status postgresql` and `sudo -u postgres psql -l` (`vikunja` must own the `vikunja` database) |
| HTTPS certificate expired | Renewal is automatic; check `journalctl -u traefik`. `/var/lib/traefik/acme.json` must be 0600 and owned by `traefik` |

## Contact & Support

- Git repository: https://github.com/tobiornot2b/dotfiles
- Server admin: Tobias
