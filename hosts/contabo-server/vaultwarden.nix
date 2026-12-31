{ config, lib, ... }:

let
  # Tailscale Service, only resolvable and reachable inside the tailnet.
  domain = "psw.tailde2048.ts.net";
  address = "127.0.0.1";
  port = 8222;
in
{
  services.vaultwarden = {
    enable = true;
    inherit domain;

    # Own database on the shared PostgreSQL server (see vikunja.nix), with
    # passwordless peer authentication over the local socket.
    dbBackend = "postgresql";
    configurePostgres = true;

    # No ADMIN_TOKEN is set, so the admin page stays disabled.
    config = {
      ROCKET_ADDRESS = address;
      ROCKET_PORT = port;
      # Set to true temporarily to add another account.
      SIGNUPS_ALLOWED = false;
      # Set by tailscaled. Needed for per-client login rate limits and logs.
      IP_HEADER = "X-Forwarded-For";
    };
  };

  # See vikunja.nix for the background.
  systemd.services.vaultwarden-tailscale = {
    description = "Expose Vaultwarden privately as Tailscale Service svc:psw";
    wantedBy = [ "multi-user.target" ];
    # Not in parallel with the others, all of them change the same serve config.
    after = [ "tailscaled.service" "vikunja-tailscale.service" "kimai-tailscale.service" ];
    requires = [ "tailscaled.service" ];
    partOf = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # tailscaled may not be logged in and online yet right after boot.
      Restart = "on-failure";
      RestartSec = "30s";
      ExecStart = "${lib.getExe config.services.tailscale.package} serve --bg --service=svc:psw --https=443 http://${address}:${toString port}";
      ExecStop = "${lib.getExe config.services.tailscale.package} serve clear svc:psw";
    };
  };
}
