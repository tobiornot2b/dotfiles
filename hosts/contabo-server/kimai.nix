{ config, lib, pkgs, ... }:

let
  # Tailscale Service, only resolvable and reachable inside the tailnet.
  domain = "time.tailde2048.ts.net";
  address = "127.0.0.1";
  port = 8001;

  # Kimai's management CLI, run as the service user:
  #   sudo kimai-console kimai:user:create <name> <email> ROLE_SUPER_ADMIN
  kimaiConsole = pkgs.writeShellScriptBin "kimai-console" ''
    exec ${pkgs.util-linux}/bin/runuser -u kimai -- \
      ${config.services.nginx.virtualHosts.${domain}.root}/../bin/console "$@"
  '';
in
{
  # Database, database user and schema migrations are handled by the module.
  # The user logs in through the Unix socket, so there is no password.
  services.kimai.sites.${domain}.settings.kimai = {
    user = {
      registration = false;
      # No mail server is configured, so reset mails could not be sent.
      password_reset = false;
    };
    defaults = {
      user = {
        timezone = "Europe/Berlin";
        language = "de";
      };
      customer.timezone = "Europe/Berlin";
    };
  };

  # Kimai only supports MySQL/MariaDB, so it cannot use the PostgreSQL server.
  services.mysql = {
    # Major upgrades need a manual migration, so pin the version explicitly.
    package = pkgs.mariadb_114;
    settings.mysqld.skip-networking = true;
  };

  systemd.services."kimai-init-${domain}".requires = [ "mysql.service" ];

  # tailscaled terminates HTTPS and passes the original scheme and client on.
  services.phpfpm.pools."kimai-${domain}".phpEnv.TRUSTED_PROXIES = address;

  services.nginx.virtualHosts.${domain}.listen = [
    { addr = address; inherit port; }
  ];

  environment.systemPackages = [ kimaiConsole ];

  # See vikunja.nix for the background.
  systemd.services.kimai-tailscale = {
    description = "Expose Kimai privately as Tailscale Service svc:time";
    wantedBy = [ "multi-user.target" ];
    # Not in parallel with the other service, both change the same serve config.
    after = [ "tailscaled.service" "vikunja-tailscale.service" ];
    requires = [ "tailscaled.service" ];
    partOf = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # tailscaled may not be logged in and online yet right after boot.
      Restart = "on-failure";
      RestartSec = "30s";
      ExecStart = "${lib.getExe config.services.tailscale.package} serve --bg --service=svc:time --https=443 http://${address}:${toString port}";
      ExecStop = "${lib.getExe config.services.tailscale.package} serve clear svc:time";
    };
  };
}
