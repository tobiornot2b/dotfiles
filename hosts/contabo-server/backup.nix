{ config, lib, pkgs, ... }:

let
  # Runs after every backup, successful or not. Success is sent silently,
  # failure with sound. A Telegram outage must never fail the backup itself.
  # Argument: the display name of the service.
  # The URL goes through stdin, so the bot token does not show up in `ps`.
  notifyTelegram = pkgs.writeShellScript "backup-notify" ''
    now="$(${pkgs.coreutils}/bin/date '+%d.%m.%Y %H:%M')"
    if [ "$SERVICE_RESULT" = success ]; then
      silent=true
      text="✅ $1-Backup erfolgreich und geprüft ($now)"
    else
      silent=false
      text="❌ $1-Backup fehlgeschlagen ($now, $SERVICE_RESULT)"
    fi

    ${pkgs.curl}/bin/curl --config - \
      --fail --silent --show-error --output /dev/null \
      --max-time 10 --retry 5 \
      --data-urlencode "chat_id=$TELEGRAM_CHAT_ID" \
      --data-urlencode "text=$text" \
      --data "disable_notification=$silent" \
      <<< "url = \"https://api.telegram.org/bot$TELEGRAM_BOT_TOKEN/sendMessage\"" \
      || echo "Telegram notification failed" >&2
    exit 0
  '';

  # Nightly backup of one service. `dump` writes a consistent copy of its data
  # to "$staging"; the service is stopped meanwhile, so that database and files
  # match. Restic then encrypts and uploads that directory to Google Drive
  # through rclone, into a separate repository for each service.
  mkBackup =
    {
      name,
      title,
      units, # stopped during the dump
      database, # unit of the database server
      startAt,
      packages,
      dump,
    }:
    {
      systemd.services."${name}-backup" = {
        description = "Back up ${title} to the encrypted Restic repository on Google Drive";

        after = [
          database
          "network-online.target"
          "agenix-identity.service"
          "agenix.service"
        ]
        ++ units;

        # Not the service itself: the script stops it, which would stop this
        # unit too.
        requires = [ database ];

        wants = [ "network-online.target" ];

        path = packages ++ (with pkgs; [ restic rclone rsync coreutils diffutils util-linux ]);

        environment = {
          RESTIC_REPOSITORY = "rclone:gdrive:backups/contabo-server/${name}";
          RCLONE_CONFIG = "/run/${name}-backup/rclone.conf";
          RESTIC_PASSWORD_FILE = config.age.secrets."restic-password".path;
          XDG_CACHE_HOME = "/var/cache/${name}-backup";
        };

        serviceConfig = {
          Type = "oneshot";
          CacheDirectory = "${name}-backup";
          RuntimeDirectory = "${name}-backup";
          RuntimeDirectoryMode = "0700";
          StateDirectory = "${name}-backup";
          StateDirectoryMode = "0700";
          EnvironmentFile = [
            # Optional ("-"): a missing Telegram secret must not block backups.
            "-${config.age.secrets."telegram.env".path}"
          ];
          ExecStopPost = "${notifyTelegram} ${title}";
        };

        script = ''
          set -euo pipefail
          umask 077

          # rclone writes refreshed access tokens back to its config, so give it a
          # private writable copy of the secret.
          install -m 0600 ${config.age.secrets."rclone-gdrive.conf".path} "$RCLONE_CONFIG"

          # Keep this path stable, so Restic can compare against the last snapshot.
          staging="$STATE_DIRECTORY/${name}"
          verify="$STATE_DIRECTORY/verify"
          rm -rf "$staging" "$verify"
          mkdir "$staging"
          stopped=0

          cleanup() {
            if [ "$stopped" -eq 1 ]; then
              systemctl start ${toString units} || true
            fi
            rm -rf "$staging" "$verify"
          }
          trap cleanup EXIT

          stopped=1
          systemctl stop ${toString units}

          ${dump}

          systemctl start ${toString units}
          stopped=0

          # Initialize only if the repository really does not exist (exit code 10),
          # not on network or authentication errors.
          rc=0
          restic cat config >/dev/null || rc=$?
          if [ "$rc" -eq 10 ]; then
            restic init
          elif [ "$rc" -ne 0 ]; then
            exit "$rc"
          fi

          # Group by host and tag instead of by path, so retention keeps working
          # even if the staging path changes.
          restic backup --tag ${name} --group-by host,tags "$staging"

          # Verify: download the new snapshot again and compare it with the source.
          restic restore "latest:$staging" --tag ${name} --target "$verify"
          diff --recursive --no-dereference "$staging" "$verify"
          echo "Snapshot verified"

          restic forget --prune \
            --tag ${name} \
            --group-by host,tags \
            --keep-daily 7 \
            --keep-weekly 4 \
            --keep-monthly 12 \
            --keep-yearly 3
        '';
      };

      systemd.timers."${name}-backup" = {
        description = "Run the ${title} backup every night";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = startAt;
          Persistent = true;
        };
      };
    };

  kimaiSite = "time.tailde2048.ts.net";
in
lib.mkMerge [
{
  environment.systemPackages = [ pkgs.restic pkgs.rclone ];

  # Google Drive access (OAuth client and token, scope drive.file) for the
  # encrypted, off-site Restic repository. The repository password is
  # deliberately kept in a separate secret file.
  age.secrets."rclone-gdrive.conf" = {
    file = ../../secrets/contabo-server/rclone-gdrive.conf.age;
    path = "/run/agenix/rclone-gdrive.conf";
    owner = "root";
    group = "root";
    mode = "0400";
  };

  # Former S3 repository. No longer written to, kept as a fallback until the
  # AWS bucket is deleted.
  age.secrets."restic-s3.env" = {
    file = ../../secrets/contabo-server/restic-s3.env.age;
    path = "/run/agenix/restic-s3.env";
    owner = "root";
    group = "root";
    mode = "0400";
  };

  age.secrets."restic-password" = {
    file = ../../secrets/contabo-server/restic-password.age;
    path = "/run/agenix/restic-password";
    owner = "root";
    group = "root";
    mode = "0400";
  };

  # TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID for backup notifications.
  age.secrets."telegram.env" = {
    file = ../../secrets/contabo-server/telegram.env.age;
    path = "/run/agenix/telegram.env";
    owner = "root";
    group = "root";
    mode = "0400";
  };
}

(mkBackup {
  name = "vikunja";
  title = "Vikunja";
  units = [ "vikunja.service" ];
  database = "postgresql.target";
  startAt = "*-*-* 01:00:00";
  packages = [ config.services.postgresql.package ];
  dump = ''
    runuser -u postgres -- pg_dump --format=custom \
      ${config.services.vikunja.database.database} > "$staging/vikunja.pg.dump"

    if [ -d /var/lib/vikunja/files ]; then
      rsync -a /var/lib/vikunja/files/ "$staging/files/"
    fi
  '';
})

(mkBackup {
  name = "kimai";
  title = "Kimai";
  units = [ "phpfpm-kimai-${kimaiSite}.service" ];
  database = "mysql.service";
  startAt = "*-*-* 01:15:00";
  packages = [ config.services.mysql.package ];
  # .env is generated on every start, cache and log can be thrown away.
  dump = ''
    mariadb-dump --single-transaction --routines --triggers --hex-blob \
      --skip-dump-date --default-character-set=utf8mb4 \
      ${config.services.kimai.sites.${kimaiSite}.database.name} > "$staging/kimai.sql"

    rsync -a --exclude=/cache --exclude=/log --exclude=/.env \
      /var/lib/kimai/${kimaiSite}/ "$staging/files/"
  '';
})

(mkBackup {
  name = "vaultwarden";
  title = "Vaultwarden";
  units = [ "vaultwarden.service" ];
  database = "postgresql.target";
  startAt = "*-*-* 01:30:00";
  packages = [ config.services.postgresql.package ];
  # Attachments, sends and the RSA key that signs the login tokens.
  dump = ''
    runuser -u postgres -- pg_dump --format=custom vaultwarden \
      > "$staging/vaultwarden.pg.dump"

    rsync -a --exclude=/icon_cache --exclude=/tmp \
      /var/lib/vaultwarden/ "$staging/files/"
  '';
})

(mkBackup {
  name = "paperless";
  title = "Paperless";
  units = [
    "paperless-scheduler.service"
    "paperless-task-queue.service"
    "paperless-consumer.service"
    "paperless-web.service"
  ];
  database = "postgresql.target";
  startAt = "*-*-* 01:45:00";
  packages = [ config.services.postgresql.package ];
  # Documents, thumbnails and the secret key. The search index is rebuilt from
  # the database, logs can be thrown away.
  dump = ''
    runuser -u postgres -- pg_dump --format=custom paperless \
      > "$staging/paperless.pg.dump"

    rsync -a --exclude=/index --exclude=/log \
      ${config.services.paperless.dataDir}/ "$staging/files/"
  '';
})

(mkBackup {
  name = "mealie";
  title = "Mealie";
  units = [ "mealie.service" ];
  database = "postgresql.target";
  startAt = "*-*-* 02:00:00";
  packages = [ config.services.postgresql.package ];
  # Recipe images and attachments, and the keys that sign the login tokens.
  dump = ''
    runuser -u postgres -- pg_dump --format=custom mealie \
      > "$staging/mealie.pg.dump"

    rsync -a --exclude=/.temp --exclude='/mealie.log*' \
      /var/lib/mealie/ "$staging/files/"
  '';
})
]
