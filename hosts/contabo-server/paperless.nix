{ config, lib, ... }:

let
  # Tailscale Service, only resolvable and reachable inside the tailnet.
  domain = "docs.tailde2048.ts.net";
  cfg = config.services.paperless;
in
{
  services.paperless = {
    enable = true;
    inherit domain;
    address = "127.0.0.1";

    # Own database on the shared PostgreSQL server (see vikunja.nix), with
    # passwordless peer authentication over the local socket.
    database.createLocally = true;

    # Ship all OCR languages. A shorter list would mean building Tesseract,
    # OCRmyPDF and Paperless on this server instead of using the binary cache.
    tesseractLanguages = null;

    settings = {
      PAPERLESS_OCR_LANGUAGE = "deu+eng";
      # Set by tailscaled, which terminates HTTPS.
      PAPERLESS_PROXY_SSL_HEADER = [ "HTTP_X_FORWARDED_PROTO" "https" ];
    };
  };

  # Let a document that is being processed finish before the nightly backup or a
  # deployment stops the worker. "mixed" spares the running OCR processes.
  systemd.services.paperless-task-queue.serviceConfig = {
    KillMode = "mixed";
    TimeoutStopSec = "10min";
  };

  # See vikunja.nix for the background.
  systemd.services.paperless-tailscale = {
    description = "Expose Paperless privately as Tailscale Service svc:docs";
    wantedBy = [ "multi-user.target" ];
    # Not in parallel with the others, all of them change the same serve config.
    after = [
      "tailscaled.service"
      "vikunja-tailscale.service"
      "kimai-tailscale.service"
      "vaultwarden-tailscale.service"
    ];
    requires = [ "tailscaled.service" ];
    partOf = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # tailscaled may not be logged in and online yet right after boot.
      Restart = "on-failure";
      RestartSec = "30s";
      ExecStart = "${lib.getExe config.services.tailscale.package} serve --bg --service=svc:docs --https=443 http://${cfg.address}:${toString cfg.port}";
      ExecStop = "${lib.getExe config.services.tailscale.package} serve clear svc:docs";
    };
  };
}
