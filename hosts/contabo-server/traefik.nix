{ config, ... }:

let
  # Bind only to the public IP, so Tailscale Serve can own :443 on the tailnet
  # IP. A wildcard bind fails whenever tailscaled starts first (e.g. on boot).
  publicIp = "62.84.178.194";
in
{
  # Reverse proxy. Routes are defined next to the service they belong to, see
  # vikunja.nix.
  services.traefik = {
    enable = true;

    # $ACME_EMAIL is substituted into the static config at startup.
    environmentFiles = [ config.age.secrets."apps.env".path ];

    staticConfigOptions = {
      global = {
        checkNewVersion = false;
        sendAnonymousUsage = false;
      };

      entryPoints = {
        web = {
          address = "${publicIp}:80";
          http.redirections.entryPoint = {
            to = "websecure";
            scheme = "https";
          };
        };
        websecure.address = "${publicIp}:443";
      };

      certificatesResolvers.letsencrypt.acme = {
        email = "$ACME_EMAIL";
        storage = "${config.services.traefik.dataDir}/acme.json";
        httpChallenge.entryPoint = "web";
      };
    };
  };

  # apps.env is shared: keep Vikunja's secret out of the internet-facing process.
  systemd.services.traefik.serviceConfig.UnsetEnvironment = [
    "VIKUNJA_SERVICE_JWTSECRET"
    "POSTGRES_PASSWORD"
  ];

  networking.firewall.allowedTCPPorts = [ 80 443 ];
}
