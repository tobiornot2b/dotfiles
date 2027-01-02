# Contabo Server Configuration

Services running on a Contabo VPS at `62.84.178.194`, managed entirely with native
NixOS modules (no Docker).

## Architecture Overview

```
Tailnet device (HTTPS on port 443)
         ↓
    Tailscale Service svc:todo   https://todo.tailde2048.ts.net
         ↓
    Vikunja (todo app)           127.0.0.1:3456
         ↓
    PostgreSQL 18                /run/postgresql (Unix socket)

Tailnet device (HTTPS on port 443)
         ↓
    Tailscale Service svc:time   https://time.tailde2048.ts.net
         ↓
    nginx + PHP-FPM: Kimai       127.0.0.1:8001
         ↓
    MariaDB 11.4                 /run/mysqld (Unix socket)

Tailnet device (HTTPS on port 443)
         ↓
    Tailscale Service svc:psw    https://psw.tailde2048.ts.net
         ↓
    Vaultwarden (passwords)      127.0.0.1:8222
         ↓
    PostgreSQL 18                /run/postgresql (Unix socket)

Tailnet device (HTTPS on port 443)
         ↓
    Tailscale Service svc:docs   https://docs.tailde2048.ts.net
         ↓
    Paperless-ngx (documents)    127.0.0.1:28981
         ↓
    PostgreSQL 18, Redis         Unix sockets

Tailnet device (HTTPS on port 443)
         ↓
    Tailscale Service svc:rezepte   https://rezepte.tailde2048.ts.net
         ↓
    Mealie (recipes)             127.0.0.1:9000
         ↓
    PostgreSQL 18                /run/postgresql (Unix socket)
```

Nothing but SSH is reachable from the internet.

- **Tailscale Service** `svc:todo` (`vikunja-tailscale` in `vikunja.nix`) terminates
  HTTPS and renews the certificate itself. Services are defined in the Tailscale admin
  console. The host needs the tag `tag:server` and an approval for each service.
- **Vikunja** (`vikunja.nix`) listens on loopback only. Attachments are stored in `/var/lib/vikunja/files/`.
- **PostgreSQL** (`vikunja.nix`) uses peer authentication: the service user
  `vikunja` maps to the role `vikunja`, so there is no database password. Data is
  stored in `/var/lib/postgresql/18/`.

- **Kimai** (`kimai.nix`, time tracking) is served by nginx on loopback and advertised as
  `svc:time` by `kimai-tailscale`. State is stored in `/var/lib/kimai/time.tailde2048.ts.net/`.
- **MariaDB** (`kimai.nix`) exists only for Kimai, which does not support PostgreSQL. It
  has no TCP listener, and users log in through the Unix socket without a password.
- **Vaultwarden** (`vaultwarden.nix`, Bitwarden-compatible password manager) is advertised
  as `svc:psw` by `vaultwarden-tailscale`. It has its own database on the PostgreSQL
  server, other state is stored in `/var/lib/vaultwarden/`. The admin page is disabled.
- **Paperless-ngx** (`paperless.nix`, document archive with German and English OCR) is
  advertised as `svc:docs` by `paperless-tailscale`. It has its own database on the
  PostgreSQL server and a Redis instance as task queue. Documents are stored in
  `/var/lib/paperless/media/`. Tika and Gotenberg (Office files and mails) are not enabled.
- **Mealie** (`mealie.nix`, recipes and meal planner) is advertised as `svc:rezepte` by
  `mealie-tailscale`. It has its own database on the PostgreSQL server, images are stored
  in `/var/lib/mealie/`. Signups are closed, new accounts need an invitation or the admin.

Versions come from the `nixpkgs` input in `flake.lock`. `nix flake update` therefore
also updates Vikunja, Kimai, Vaultwarden, Paperless and Mealie, which can migrate their databases. Going back to an older
version needs a backup. PostgreSQL and MariaDB are pinned to a major version, because
major upgrades need a manual migration.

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

- **`vikunja.nix`** - Vikunja, its database and its Tailscale Service

- **`kimai.nix`** - Kimai, its database and its Tailscale Service

- **`vaultwarden.nix`** - Vaultwarden, its database and its Tailscale Service

- **`paperless.nix`** - Paperless-ngx, its database and its Tailscale Service

- **`mealie.nix`** - Mealie, its database and its Tailscale Service

- **`backup.nix`** - Nightly backups of all services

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
systemctl status vikunja vikunja-tailscale postgresql

# View logs
journalctl -u vikunja -n 50
sudo tailscale serve status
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

After a reinstall, enroll the host in the tailnet once. Then assign `tag:server` and
approve it for its services in the admin console:

```bash
sudo tailscale up
```

## Directory Structure

```
/var/lib/
├── postgresql/18/            (database files)
├── vikunja/files/            (attachments, symlink into /var/lib/private)
├── mysql/                    (MariaDB database files)
├── kimai/<domain>/           (uploads, invoices, app secret, cache)
├── vaultwarden/              (attachments, sends, token signing key)
├── paperless/                (documents, thumbnails, search index, secret key)
├── mealie/                   (recipe images, token signing keys)
├── vikunja-backup/           (staging directory during a backup)
├── kimai-backup/             (staging directory during a backup)
├── vaultwarden-backup/       (staging directory during a backup)
├── paperless-backup/         (staging directory during a backup)
└── mealie-backup/            (staging directory during a backup)
```

## Networking

### Firewall Rules
- **Port 22** (SSH) - allowed, key only
- **Port 41641/udp** (Tailscale) - allowed
- **Ports 80 and 443** - closed, HTTPS is only served inside the tailnet
- **Port 5432** (PostgreSQL) - **NOT exposed**, Vikunja, Vaultwarden, Paperless and Mealie use the Unix socket
- **Port 3306** (MariaDB) - disabled, Kimai uses the Unix socket

### DNS
- `todo.tailde2048.ts.net` → virtual IP of the Tailscale Service, through MagicDNS
- `time.tailde2048.ts.net`, `psw.tailde2048.ts.net`, `docs.tailde2048.ts.net`,
  `rezepte.tailde2048.ts.net` → the same for Kimai, Vaultwarden, Paperless and Mealie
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
journalctl -u vikunja -u postgresql -f

# Test Vikunja locally (use https://todo.tailde2048.ts.net from a tailnet device)
curl http://127.0.0.1:3456/api/v1/info
```

### Kimai Users

Registration and password reset by mail are disabled. Manage users in the web interface or
on the server (`sudo kimai-console list kimai` shows all commands):

```bash
sudo kimai-console kimai:user:create <name> <email> ROLE_SUPER_ADMIN   # asks for a password
sudo kimai-console kimai:user:password <name>
```

### Paperless Administration

The first visitor of the web interface creates the admin account, after that signups are
closed. `sudo paperless-manage` runs Paperless management commands, for example:

```bash
sudo paperless-manage changepassword <name>
sudo paperless-manage document_sanity_checker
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

### Automated Backups

| Timer (Europe/Berlin) | Contents | Restic repository |
|---|---|---|
| `vikunja-backup.timer`, 01:00 | `vikunja.pg.dump`, `files/` | `rclone:gdrive:backups/contabo-server/vikunja` |
| `kimai-backup.timer`, 01:15 | `kimai.sql`, `files/` | `rclone:gdrive:backups/contabo-server/kimai` |
| `vaultwarden-backup.timer`, 01:30 | `vaultwarden.pg.dump`, `files/` | `rclone:gdrive:backups/contabo-server/vaultwarden` |
| `paperless-backup.timer`, 01:45 | `paperless.pg.dump`, `files/` | `rclone:gdrive:backups/contabo-server/paperless` |
| `mealie-backup.timer`, 02:00 | `mealie.pg.dump`, `files/` | `rclone:gdrive:backups/contabo-server/mealie` |

All come from the function `mkBackup` in `backup.nix`. A run briefly stops the service,
writes a logical database dump plus a copy of its files, and sends them to the encrypted
Restic repository. It then downloads the new snapshot again and compares it with the
source. Raw database directories are intentionally not copied. Retention: 7 daily,
4 weekly, 12 monthly, 3 yearly snapshots.

Each run copies all files to the staging directory and downloads them again for the check,
so it temporarily needs about twice the size of the data on disk. Keep an eye on this as
the Paperless archive grows.

Create the two agenix secrets before deploying:

```bash
cd secrets
agenix -e contabo-server/rclone-gdrive.conf.age < ~/.config/rclone/rclone.conf
rm ~/.config/rclone/rclone.conf
agenix -e contabo-server/restic-password.age
```

`restic-password.age` contains only a long, unique repository password. Keep
an offline recovery copy of that password, and not only in Vaultwarden: it is needed to
restore Vaultwarden itself.

After every run, a Telegram bot reports the result for each service: silently on success, with
sound on failure. If a daily message is missing, the timer did not run or
the server is down. The bot is configured in
`secrets/contabo-server/telegram.env.age`:

```dotenv
TELEGRAM_BOT_TOKEN=...
TELEGRAM_CHAT_ID=...
```

Useful commands on the server:

```bash
sudo systemctl start vikunja-backup.service   # or kimai-backup.service
systemctl list-timers '*-backup.timer'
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

For Kimai, replace `vikunja` with `kimai` in the repository, tag and target.

To load the Vikunja dump into the
database (this replaces all current data):

```bash
systemctl stop vikunja
runuser -u postgres -- dropdb vikunja
runuser -u postgres -- createdb --owner=vikunja vikunja
runuser -u postgres -- pg_restore --no-owner --role=vikunja --exit-on-error \
  --dbname=vikunja < /path/to/vikunja.pg.dump
systemctl start vikunja
```

The same for Kimai. `kimai-init` applies missing migrations and rebuilds the cache:

```bash
site=time.tailde2048.ts.net
systemctl stop "phpfpm-kimai-$site"
mariadb -e 'DROP DATABASE kimai; CREATE DATABASE kimai CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci'
mariadb kimai < /path/to/kimai.sql
rsync -a --chown=kimai:nginx /path/to/files/ "/var/lib/kimai/$site/"
systemctl start "kimai-init-$site" "phpfpm-kimai-$site"
```

Vaultwarden works like Vikunja, with `vaultwarden` as service, database and role. Also
restore its files before starting it:

```bash
rsync -a --chown=vaultwarden:vaultwarden /path/to/files/ /var/lib/vaultwarden/
```

Paperless works the same way, with `paperless` as database and role. Stopping the scheduler
also stops the web server and the consumer, and starting it starts all of them. The
search index is not part of the backup and is rebuilt from the database:

```bash
systemctl stop paperless-scheduler paperless-task-queue
# load paperless.pg.dump as shown for Vikunja
rsync -a --chown=paperless:paperless /path/to/files/ /var/lib/paperless/
systemctl start paperless-scheduler
paperless-manage document_index reindex
```

Mealie also works like Vikunja, with `mealie` as service, database and role. Its files
belong to a dynamic user, systemd corrects the owner at the next start:

```bash
rsync -a /path/to/files/ /var/lib/mealie/
```

## Adding a Service

1. Create `<service>.nix` next to `vikunja.nix` and import it in `default.nix`.
   Prefer the native NixOS module.
2. Bind the service to `127.0.0.1`. Define a Tailscale Service (`tcp:443`) in the admin
   console **before** the first deployment, and advertise it with its own systemd unit, as in
   `vikunja.nix`. Then approve this host for it. If no approval request shows up, stop the
   unit, wait a few seconds and start it again.
3. Add secrets with agenix, one file per service.
4. Add a `mkBackup` entry in `backup.nix`.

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
| Page not reachable | The device must be connected to the tailnet; on the server check `sudo tailscale serve status` |

## Contact & Support

- Git repository: https://github.com/tobiornot2b/dotfiles
- Server admin: Tobias
