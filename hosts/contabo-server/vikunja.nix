{ config, lib, pkgs, ... }:

let
  # Only resolvable and reachable inside the tailnet.
  domain = "contabo-server.tailde2048.ts.net";
  cfg = config.services.vikunja;
in
{
  services.vikunja = {
    enable = true;
    address = "127.0.0.1";
    frontendScheme = "https";
    frontendHostname = domain;

    # Passwordless peer authentication over the local socket: the service user
    # and the database role are both called "vikunja".
    database = {
      type = "postgres";
      host = "/run/postgresql";
    };

    settings.service.enableregistration = false;

    # Provides VIKUNJA_SERVICE_JWTSECRET.
    environmentFiles = [ config.age.secrets."apps.env".path ];
  };

  systemd.services.vikunja = {
    requires = [ "postgresql.target" ];
  };

  services.postgresql = {
    enable = true;
    # Major upgrades need a manual migration, so pin the version explicitly.
    package = pkgs.postgresql_18;
    enableTCPIP = false;
    ensureDatabases = [ cfg.database.database ];
    ensureUsers = [
      {
        name = cfg.database.user;
        ensureDBOwnership = true;
      }
    ];
  };

  # Tailscale Service: own name and certificate inside the tailnet. It has to be
  # defined in the admin console, and this host approved for it. The NixOS module
  # (services.tailscale.serve) cannot serve HTTPS for a plain HTTP backend.
  systemd.services.vikunja-tailscale-service = {
    description = "Expose Vikunja privately as Tailscale Service svc:todo";
    wantedBy = [ "multi-user.target" ];
    after = [ "tailscaled.service" ];
    requires = [ "tailscaled.service" ];
    partOf = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # tailscaled may not be logged in and online yet right after boot.
      Restart = "on-failure";
      RestartSec = "30s";
      ExecStart = "${lib.getExe config.services.tailscale.package} serve --bg --service=svc:todo --https=443 http://${cfg.address}:${toString cfg.port}";
      ExecStop = "${lib.getExe config.services.tailscale.package} serve clear svc:todo";
    };
  };

  # Tailscale Serve terminates HTTPS on the tailnet IP and manages the
  # certificate. Nothing is published on the public interface.
  systemd.services.vikunja-tailscale = {
    description = "Expose Vikunja privately through Tailscale Serve";
    wantedBy = [ "multi-user.target" ];
    after = [ "tailscaled.service" ];
    requires = [ "tailscaled.service" ];
    partOf = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # tailscaled may not be logged in and online yet right after boot.
      Restart = "on-failure";
      RestartSec = "30s";
      ExecStart = "${lib.getExe config.services.tailscale.package} serve --bg --https=443 http://${cfg.address}:${toString cfg.port}";
      ExecStop = "${lib.getExe config.services.tailscale.package} serve --https=443 off";
    };
  };
}
