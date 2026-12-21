{ pkgs, ... }: {
  homebrew.enable = true;
  homebrew.enableZshIntegration = true;
  homebrew.onActivation.autoUpdate = true;
  homebrew.onActivation.upgrade = true;

  homebrew.taps = [
    {
      name = "nikitabobko/tap";
      trusted = true;
    }
  ];

  homebrew.brews = [
    # For podman the following commands need to be run for setup:
    # podman machine init
    # podman machine start
    "podman"
    "podman-compose"
    "tailscale"
    "netbirdio/tap/netbird"
  ];

  homebrew.casks = [
    "t3-code"
    "aerospace"
    "ghostty"
    "vorssaint"
    "sweet-home3d"
    "logseq"
    "logseq-og"
    "dbeaver-community"
    "google-chrome"
    "kdenlive"
    "bruno"
    "discord"
    "steam"
    "keymapp"
    "homerow"
    "zen"
    "chatgpt"
    "obs"
    "zoom"
  ];
}
