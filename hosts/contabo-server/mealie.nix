{ config, lib, ... }:

let
  # Tailscale Service, only resolvable and reachable inside the tailnet.
  domain = "rezepte.tailde2048.ts.net";
  cfg = config.services.mealie;
in
{
  services.mealie = {
    enable = true;
    listenAddress = "127.0.0.1"; # the module default is 0.0.0.0

    # Own database on the shared PostgreSQL server (see vikunja.nix), with
    # passwordless peer authentication over the local socket.
    database.createLocally = true;

    settings = {
      BASE_URL = "https://${domain}";
      # Accounts are created by the admin or through invitation links.
      ALLOW_SIGNUP = false;
      # Only trust forwarded headers from tailscaled.
      HOST_IP = "127.0.0.1";
    };
  };

  # See vikunja.nix for the background.
  systemd.services.mealie-tailscale = {
    description = "Expose Mealie privately as Tailscale Service svc:rezepte";
    wantedBy = [ "multi-user.target" ];
    # Not in parallel with the others, all of them change the same serve config.
    after = [
      "tailscaled.service"
      "vikunja-tailscale.service"
      "kimai-tailscale.service"
      "vaultwarden-tailscale.service"
      "paperless-tailscale.service"
    ];
    requires = [ "tailscaled.service" ];
    partOf = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # tailscaled may not be logged in and online yet right after boot.
      Restart = "on-failure";
      RestartSec = "30s";
      ExecStart = "${lib.getExe config.services.tailscale.package} serve --bg --service=svc:rezepte --https=443 http://${cfg.listenAddress}:${toString cfg.port}";
      ExecStop = "${lib.getExe config.services.tailscale.package} serve clear svc:rezepte";
    };
  };
}
