{ config, pkgs, ... }:

let
  domain = "todo.tobiornot2b.com";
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
    # Not needed by Vikunja, see traefik.nix.
    serviceConfig.UnsetEnvironment = [ "ACME_EMAIL" ];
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

  services.traefik.dynamicConfigOptions.http = {
    routers.vikunja = {
      rule = "Host(`${domain}`)";
      entryPoints = [ "websecure" ];
      service = "vikunja";
      tls.certResolver = "letsencrypt";
    };
    services.vikunja.loadBalancer.servers = [
      { url = "http://${cfg.address}:${toString cfg.port}"; }
    ];
  };
}
