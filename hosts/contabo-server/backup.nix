{ config, pkgs, ... }:

let
  # Runs after every backup, successful or not. Success is sent silently,
  # failure with sound. A Telegram outage must never fail the backup itself.
  # The URL goes through stdin, so the bot token does not show up in `ps`.
  notifyTelegram = pkgs.writeShellScript "vikunja-backup-notify" ''
    now="$(${pkgs.coreutils}/bin/date '+%d.%m.%Y %H:%M')"
    if [ "$SERVICE_RESULT" = success ]; then
      silent=true
      text="✅ Vikunja-Backup erfolgreich ($now)"
    else
      silent=false
      text="❌ Vikunja-Backup fehlgeschlagen ($now, $SERVICE_RESULT)"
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
in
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

  # First create a consistent, logical PostgreSQL dump and a copy of Vikunja's
  # attachment directory. Restic then encrypts and uploads that staging
  # directory to Google Drive through rclone. The short Vikunja stop prevents
  # writes from producing a database/files mismatch.
  systemd.services.vikunja-backup = {
    description = "Back up Vikunja to the encrypted Restic repository on Google Drive";

    after = [
      "postgresql.target"
      "vikunja.service"
      "network-online.target"
      "agenix-identity.service"
      "agenix.service"
    ];

    # Not vikunja.service: the script stops it, which would stop this unit too.
    requires = [ "postgresql.target" ];

    wants = [ "network-online.target" ];

    path = with pkgs; [ config.services.postgresql.package restic rclone rsync coreutils util-linux ];

    environment = {
      RESTIC_REPOSITORY = "rclone:gdrive:backups/contabo-server/vikunja";
      RCLONE_CONFIG = "/run/vikunja-backup/rclone.conf";
      RESTIC_PASSWORD_FILE = config.age.secrets."restic-password".path;
      XDG_CACHE_HOME = "/var/cache/vikunja-backup";
    };

    serviceConfig = {
      Type = "oneshot";
      CacheDirectory = "vikunja-backup";
      RuntimeDirectory = "vikunja-backup";
      RuntimeDirectoryMode = "0700";
      StateDirectory = "vikunja-backup";
      StateDirectoryMode = "0700";
      EnvironmentFile = [
        # Optional ("-"): a missing Telegram secret must not block backups.
        "-${config.age.secrets."telegram.env".path}"
      ];
      ExecStopPost = notifyTelegram;
    };

    script = ''
      set -euo pipefail
      umask 077

      # rclone writes refreshed access tokens back to its config, so give it a
      # private writable copy of the secret.
      install -m 0600 ${config.age.secrets."rclone-gdrive.conf".path} "$RCLONE_CONFIG"

      # Keep this path stable, so Restic can compare against the last snapshot.
      staging="$STATE_DIRECTORY/vikunja"
      rm -rf "$staging"
      mkdir "$staging"
      vikunja_stopped=0

      cleanup() {
        if [ "$vikunja_stopped" -eq 1 ]; then
          systemctl start vikunja.service || true
        fi
        rm -rf "$staging"
      }
      trap cleanup EXIT

      vikunja_stopped=1
      systemctl stop vikunja.service

      runuser -u postgres -- pg_dump --format=custom \
        ${config.services.vikunja.database.database} > "$staging/vikunja.pg.dump"

      if [ -d /var/lib/vikunja/files ]; then
        rsync -a /var/lib/vikunja/files/ "$staging/files/"
      fi

      systemctl start vikunja.service
      vikunja_stopped=0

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
      restic backup --tag vikunja --group-by host,tags "$staging"
      restic forget --prune \
        --tag vikunja \
        --group-by host,tags \
        --keep-daily 7 \
        --keep-weekly 4 \
        --keep-monthly 12 \
        --keep-yearly 3
    '';
  };

  systemd.timers.vikunja-backup = {
    description = "Run the Vikunja backup every night at 01:00";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 01:00:00";
      Persistent = true;
    };
  };
}
