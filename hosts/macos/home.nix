{pkgs, config, ...}: {
  imports = [
    ../../home/core.nix
    ../../home/ai.nix
    ../../home/shell
    ../../home/neovim/default.nix
  ];

  home.file.".aerospace.toml".source = ./aerospace.toml;
  programs.sketchybar = {
    enable = true;
    service.enable = false; # AeroSpace starts SketchyBar.
    config = ''
      # GUI apps do not inherit the Nix user profile in PATH.
      export PATH=/etc/profiles/per-user/tobias.taschenberger/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin

      # A translucent dark bar, inspired by neutonfoo's SketchyBar palette.
      sketchybar --bar position=top topmost=on height=32 color=0x8024283b padding_left=10 padding_right=10

      sketchybar --default icon.color=0xffffffff label.color=0xffffffff \
        label.font="SF Pro:Regular:13.0" padding_left=6 padding_right=6

      # AeroSpace workspaces are separate from macOS Spaces. Create one item for
      # each workspace bound in aerospace.toml and highlight the focused one.
      sketchybar --add event aerospace_workspace_change
      for sid in 1 2 3 4 5 6 7 8 9; do
        sketchybar --add item "workspace.$sid" left \
          --subscribe "workspace.$sid" aerospace_workspace_change \
          --set "workspace.$sid" icon.drawing=off label="$sid" \
            label.color=0xffa9b1d6 label.highlight_color=0xffc0caf5 \
            label.width=dynamic label.align=center label.padding_left=0 label.padding_right=0 \
            padding_left=3 padding_right=3 \
            background.color=0xdd1f2335 background.border_color=0xff7aa2f7 \
            background.border_width=2 background.corner_radius=7 \
            background.height=20 background.drawing=off \
            click_script="/opt/homebrew/bin/aerospace workspace $sid" \
            script='if [ "$NAME" = "workspace.$FOCUSED_WORKSPACE" ]; then /etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" background.drawing=on label.highlight=on label.width=26; else /etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" background.drawing=off label.highlight=off label.width=dynamic; fi'
      done

      # The narrow glyph for 1 sits slightly right of its visual center.
      sketchybar --set workspace.1 background.x_offset=2

      sketchybar --add item front_app left \
        --set front_app icon.drawing=off \
          script='/etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" label="$INFO"' \
        --subscribe front_app front_app_switched

      sketchybar --add item clock right \
        --set clock icon.drawing=off update_freq=60 \
          script='/etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" label="$(date "+%a %d %b %H:%M")"'

      # Initialize the highlight before the first workspace switch.
      sketchybar --update
      focused=$(/opt/homebrew/bin/aerospace list-workspaces --focused 2>/dev/null)
      if [ -n "$focused" ]; then
        sketchybar --trigger aerospace_workspace_change FOCUSED_WORKSPACE="$focused"
      fi
    '';
  };

  home.username = "tobias.taschenberger";
  home.homeDirectory = "/Users/tobias.taschenberger";
  home.stateVersion = "24.11";

  programs.home-manager.enable = true;

  services.syncthing = {
    enable = true;
  };

  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "tobiornot2b";
        email = "pgpg.toby@gmail.com";
      };
    };
  };

  # Out-of-store symlink so nvim config can be edited without rebuilding.
  # home-manager owns this symlink itself, so it won't conflict with
  # programs.neovim's own managed files under .config/nvim.
  xdg.configFile."nvim".source =
    config.lib.file.mkOutOfStoreSymlink "/Users/tobias.taschenberger/.dotfiles/config/nvim";
}
