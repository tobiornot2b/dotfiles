{ config, pkgs, ... }:

let
  adminSshKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILZCMZVo8DvBYJRl0ksZsqYAn8MbCcZwUOQ7K8rZ7Vk/ tobias@dwp7953"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ6yNUxV27Kg/MucDGJEE7GMySzNLvH7HK98DgX4gJY1 tobias.maede@gmail.com"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ6hDIfFCmsCmX8dj+9CsZJpwYrJ2TohSkyL8IQnfxeU tobias.taschenberger@MN-EXLRFJ470Y77"
  ];
  paseoDockerfile = pkgs.writeText "Dockerfile.paseo" ''
    FROM ghcr.io/getpaseo/paseo:latest

    # The base image already includes Git, curl and OpenSSH. Add GitHub CLI
    # for PR-aware worktrees and Codex as the selected agent provider.
    USER root
    RUN apt-get update \
      && apt-get install -y --no-install-recommends gh \
      && rm -rf /var/lib/apt/lists/*
    RUN npm install -g @openai/codex
  '';
in
{
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
    ./backup.nix
  ];

  nixpkgs.config.allowUnfree = true;

  # Bootloader: BIOS/Legacy boot with GPT disk (via disko).
  # Do NOT set boot.loader.grub.device here — disko auto-configures
  # boot.loader.grub.devices from the EF02 BIOS boot partition in disko.nix.
  # Setting it manually causes a "duplicated devices in mirroredBoots" error.
  boot.loader.grub.enable = true;
  boot.loader.grub.useOSProber = false;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Remote LUKS unlock: a small SSH server in the initrd, reachable on port 2222
  # until the root disk is unlocked. The VNC console prompt keeps working too.
  #   ssh -t -p 2222 root@62.84.178.194 systemd-tty-ask-password-agent
  # The host key ends up unencrypted in /boot, so it must be a dedicated key,
  # NEVER the regular one (that one decrypts the agenix secrets). It has to exist
  # before the bootloader is installed; see README.md for reinstalls.
  boot.initrd.network = {
    enable = true;
    # Stage 2 sets up the static address itself; hand over a clean interface.
    flushBeforeStage2 = true;
    ssh = {
      enable = true;
      port = 2222;
      authorizedKeys = adminSshKeys;
      hostKeys = [ "/etc/secrets/initrd/ssh_host_ed25519_key" ];
    };
  };
  # Keep in sync with networking.interfaces.eth0 / defaultGateway below.
  boot.initrd.systemd.network.networks."10-wan" = {
    matchConfig.Driver = "virtio_net";
    address = [ "62.84.178.194/20" ];
    routes = [ { Gateway = "62.84.176.1"; } ];
  };

  # Hostname
  networking.hostName = "contabo-server";

  # Static IPv4 networking — Contabo VPS does not use DHCP reliably.
  # Update address/gateway/nameservers when reprovisioning a different server.
  # Gateway is the /20 subnet gateway for the 62.84.176.0/20 range.
  networking.useDHCP = false;
  networking.interfaces.eth0 = {
    ipv4.addresses = [
      {
        address = "62.84.178.194";
        prefixLength = 20;
      }
    ];
  };
  networking.defaultGateway = "62.84.176.1";
  networking.nameservers = [ "195.179.224.53" "209.126.15.53" ]; # Contabo DNS

  # Time zone
  time.timeZone = "Europe/Berlin";

  # Locale
  i18n.defaultLocale = "en_US.UTF-8";

  # SSH: root login disabled entirely, password authentication disabled.
  # Admin access goes through the "tobias" user (wheel + passwordless sudo)
  # below. If that ever breaks, use Contabo's rescue console to fix it —
  # there is no other way in (no password, no root SSH).
  services.openssh.enable = true;
  services.openssh.settings.PermitRootLogin = "no";
  services.openssh.settings.PasswordAuthentication = false;
  services.openssh.hostKeys = [
    {
      type = "ed25519";
      path = "/etc/ssh/ssh_host_ed25519_key";
    }
  ];

  # Kept so PermitRootLogin can be flipped back to "prohibit-password" for
  # emergency access without hunting down keys again; inert while "no".
  users.users.root.openssh.authorizedKeys.keys = adminSshKeys;

  # Unprivileged admin user: sudo (wheel) + docker group, key-only login.
  # No password is set anywhere on this host, so sudo trusts the SSH key
  # that got you in rather than prompting for a password you don't have.
  users.users.tobias = {
    isNormalUser = true;
    extraGroups = [ "wheel" "docker" ];
    openssh.authorizedKeys.keys = adminSshKeys;
  };
  security.sudo.wheelNeedsPassword = false;

  # Disable sleep/suspend — not meaningful on a headless server
  systemd.targets.sleep.enable = false;
  systemd.targets.suspend.enable = false;

  # Install terminfo entries for common terminal emulators (incl. Ghostty's
  # xterm-ghostty) so SSH sessions from them render correctly without the
  # manual `infocmp -x | ssh ... tic -x -` fix from ghostty.org/docs/help/terminfo.
  environment.enableAllTerminfo = true;

  environment.systemPackages = with pkgs; [
    vim
    git
    gh
    htop
    iotop
    netcat
    curl
    wget
    docker
    docker-compose
    claude-code
    codex
    nono
    nodejs_24 # latest Node.js major (bundles npm)
  ];

  # Docker
  virtualisation.docker.enable = true;

  # Private network access for administrative services. The server must still
  # be enrolled interactively after its first rebuild with `tailscale up`.
  services.tailscale.enable = true;
  networking.firewall.trustedInterfaces = [ "tailscale0" ];
  networking.firewall.allowedUDPPorts = [ 41641 ];

  # Firewall: allow HTTP and HTTPS for Traefik
  networking.firewall.allowedTCPPorts = [
    80
    443
  ];

  # Use the nftables firewall backend — required for extraInputRules below.
  networking.nftables.enable = true;

  # Allow containers on the Docker bridge network to reach these host ports.
  networking.firewall.extraInputRules = ''
    ip saddr 172.18.0.0/16 tcp dport { 9000, 9010, 8080 } accept
  '';

  # Create directories for containerized applications
  systemd.tmpfiles.rules = [
    "d /var/lib/apps 0755 root root -"
    "d /var/lib/apps/vikunja 0755 root root -"
    "d /var/lib/apps/vikunja/files 0777 root root -"
    "d /var/lib/apps/paseo 0750 root root -"
    "d /var/lib/apps/paseo/home 0700 1000 1000 -"
    "d /var/lib/apps/paseo/workspace 0750 1000 1000 -"
    # Paseo and provider CLIs run as uid/gid 1000 in the container. `Z`
    # corrects existing state too, including SQLite files created by Codex.
    "Z /var/lib/apps/paseo/home 0700 1000 1000 -"
    "Z /var/lib/apps/paseo/workspace 0750 1000 1000 -"
    "d /var/lib/apps/postgres 0755 root root -"
    "d /var/lib/apps/postgres/data 0777 root root -"
    "d /var/lib/apps/letsencrypt 0755 root root -"
    "f /var/lib/apps/letsencrypt/acme.json 0600 root root -"
  ];

  # agenix secrets
  age.secrets."apps.env" = {
    file = ../../secrets/contabo-server/apps.env.age;
    path = "/var/lib/apps/.env";
    owner = "root";
    group = "root";
    mode = "0600";
  };

  age.secrets."gh-token-tobiornot2b" = {
    file = ../../secrets/contabo-server/gh-token-tobiornot2b.age;
    owner = "tobias";
    group = "root";
    mode = "0400";
  };

  age.secrets."gh-token-omtomedical" = {
    file = ../../secrets/contabo-server/gh-token-omtomedical.age;
    owner = "tobias";
    group = "root";
    mode = "0400";
  };

  # Deploy Docker Compose file to /etc
  environment.etc."apps/docker-compose.yaml".source = ./server/docker-compose.yaml;
  environment.etc."apps/Dockerfile.paseo".source = paseoDockerfile;

  # systemd service for containerized applications stack
  systemd.services.apps-compose = {
    description = "Docker Compose applications stack";

    wantedBy = [ "multi-user.target" ];

    after = [
      "docker.service"
      "network-online.target"
      "agenix-identity.service"
      "agenix.service"
    ];

    wants = [
      "docker.service"
      "network-online.target"
    ];

    restartTriggers = [
      ./server/docker-compose.yaml
      paseoDockerfile
      config.age.secrets."apps.env".path
    ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      WorkingDirectory = "/etc/apps";
      # Paseo is network-reachable through Traefik. Refuse an activation that
      # would otherwise launch it without the mandatory daemon password.
      ExecStartPre = [
        "${pkgs.systemd}/bin/systemd-tmpfiles --create --prefix=/var/lib/apps/paseo"
        "${pkgs.gnugrep}/bin/grep -q '^PASEO_PASSWORD=.' ${config.age.secrets."apps.env".path}"
      ];

      ExecStart =
        "${pkgs.docker-compose}/bin/docker-compose "
        + "--env-file ${config.age.secrets."apps.env".path} "
        + "-f /etc/apps/docker-compose.yaml "
        + "up --detach --build --remove-orphans";

      ExecStop =
        "${pkgs.docker-compose}/bin/docker-compose "
        + "--env-file ${config.age.secrets."apps.env".path} "
        + "-f /etc/apps/docker-compose.yaml "
        + "down";
    };
  };

  # Tailscale Serve exposes Paseo only on the tailnet interface. HTTPS serves
  # the bundled browser UI; the TCP forwarder is Paseo's native direct-client
  # transport. Both proxy to the loopback-bound container and never expose it
  # through the public interface or Traefik.
  systemd.services.paseo-tailscale = {
    description = "Expose Paseo privately through Tailscale Serve";
    wantedBy = [ "multi-user.target" ];
    after = [ "tailscaled.service" "apps-compose.service" ];
    requires = [ "tailscaled.service" "apps-compose.service" ];
    partOf = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = "30s";
      ExecStart = [
        "${pkgs.tailscale}/bin/tailscale serve --bg --https=443 http://127.0.0.1:6767"
        "${pkgs.tailscale}/bin/tailscale serve --bg --tcp=6767 tcp://127.0.0.1:6767"
      ];
      ExecStop = [
        "${pkgs.tailscale}/bin/tailscale serve --tcp=6767 off"
        "${pkgs.tailscale}/bin/tailscale serve --https=443 off"
      ];
    };
  };

  # Enable Nix flakes
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  system.stateVersion = "24.11";
}
