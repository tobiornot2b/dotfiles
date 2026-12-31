{pkgs, config, ...}: let
  batteryScript = pkgs.writeShellScript "sketchybar-battery" ''
    status=$(/usr/bin/pmset -g batt) || exit 1
    if [[ "$status" =~ ([0-9]+)% ]]; then
      charge="''${BASH_REMATCH[1]}"
    else
      /etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" drawing=off
      exit 0
    fi

    if [[ "$status" == *"; charging;"* || "$status" == *"AC Power"* ]]; then
      if (( charge <= 10 )); then icon='󰢜'
      elif (( charge <= 30 )); then icon='󰂇'
      elif (( charge <= 50 )); then icon='󰢝'
      elif (( charge <= 80 )); then icon='󰂊'
      else icon='󰂅'
      fi
    else
      if (( charge <= 10 )); then icon='󰁺'
      elif (( charge <= 30 )); then icon='󰁼'
      elif (( charge <= 50 )); then icon='󰁾'
      elif (( charge <= 80 )); then icon='󰂀'
      else icon='󰁹'
      fi
    fi

    /etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" drawing=on icon="$icon" label="$charge%"
  '';
  volumeScript = pkgs.writeShellScript "sketchybar-volume" ''
    state=$(/usr/bin/osascript -e 'set v to get volume settings' -e 'return (output volume of v as text) & "," & (output muted of v as text)') || exit 1
    volume="''${state%%,*}"
    muted="''${state##*,}"
    [[ "$volume" =~ ^[0-9]+$ ]] || exit 1

    if [[ "$muted" == true ]] || (( volume == 0 )); then icon='󰖁'
    elif (( volume < 35 )); then icon='󰕿'
    elif (( volume < 70 )); then icon='󰖀'
    else icon='󰕾'
    fi

    /etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" icon="$icon" label="$volume%"
  '';
  microphoneDetector = pkgs.runCommand "microphone-active" { nativeBuildInputs = [ pkgs.stdenv.cc ]; } ''
    mkdir -p "$out/bin"
    cc -framework CoreAudio ${./microphone-active.c} -o "$out/bin/microphone-active"
  '';
  microphoneScript = pkgs.writeShellScript "sketchybar-microphone" ''
    state=$(${microphoneDetector}/bin/microphone-active) || exit 1
    /etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" drawing="$state"
  '';
  cameraDetector = pkgs.runCommand "camera-active" { nativeBuildInputs = [ pkgs.stdenv.cc ]; } ''
    mkdir -p "$out/bin"
    cc -framework CoreMediaIO ${./camera-active.c} -o "$out/bin/camera-active"
  '';
  cameraScript = pkgs.writeShellScript "sketchybar-camera" ''
    state=$(${cameraDetector}/bin/camera-active) || exit 1
    /etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" drawing="$state"
  '';
  todoApp = pkgs.runCommand "todo-app" { } ''
    app="$out/Applications/Todo.app/Contents"
    mkdir -p "$app/MacOS" "$app/Resources"
    cp ${./todo.icns} "$app/Resources/todo.icns"
    cat > "$app/MacOS/Todo" <<'SCRIPT'
    #!/bin/bash
    exec /usr/bin/open -na "Google Chrome" --args --app=https://todo.tailde2048.ts.net
    SCRIPT
    chmod +x "$app/MacOS/Todo"
    cat > "$app/Info.plist" <<'PLIST'
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
      <key>CFBundleName</key><string>Todo</string>
      <key>CFBundleIdentifier</key><string>local.todo</string>
      <key>CFBundleExecutable</key><string>Todo</string>
      <key>CFBundleIconFile</key><string>todo</string>
      <key>CFBundlePackageType</key><string>APPL</string>
    </dict></plist>
    PLIST
  '';
in {
  imports = [
    ../../home/core.nix
    ../../home/ai.nix
    ../../home/shell
    ../../home/neovim/default.nix
  ];

  home.file.".aerospace.toml".source = ./aerospace.toml;
  xdg.configFile."aerospace/focus-app.sh".source = ./focus-app.sh;
  xdg.configFile."aerospace/toggle-bar.sh".source = ./toggle-bar.sh;
  xdg.configFile."aerospace/scratchpad.sh".source = ./scratchpad.sh;
  # Spotlight/Raycast do not index symlinks into the Nix store, so copy apps.
  targets.darwin.linkApps.enable = false;
  targets.darwin.copyApps.enable = true;
  home.file.".hushlogin".text = "";
  home.sessionPath = [
    "$HOME/.local/bin"
    "$HOME/.rd/bin"
  ];
  xdg.configFile."ghostty/config".text = ''
    macos-titlebar-style = hidden
  '';
  programs.sketchybar = {
    enable = true;
    service.enable = false; # AeroSpace starts SketchyBar.
    config = ''
      # GUI apps do not inherit the Nix user profile in PATH.
      export PATH=/etc/profiles/per-user/tobias.taschenberger/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin

      # Use a transparent bar as a canvas for three opaque sections.
      sketchybar --bar position=top topmost=on height=28 margin=12 y_offset=5 \
        color=0x00000000 border_width=0 \
        padding_left=0 padding_right=0

      sketchybar --default icon.color=0xffffffff label.color=0xffffffff \
        label.font="SF Pro:Regular:13.0" padding_left=6 padding_right=6

      # AeroSpace workspaces are separate from macOS Spaces. Create one item for
      # each workspace bound in aerospace.toml and highlight the focused one.
      sketchybar --add event aerospace_workspace_change
      for sid in 1 2 3 4 5 6 7 8 9; do
        case "$sid" in
          1) name=code; icon='' ;;
          2) name=web;  icon='' ;;
          3) name=term; icon='' ;;
          4) name=todo; icon='' ;;
          5) name=chat; icon='' ;;
          *) name="$sid"; icon="" ;;
        esac
        if [ -n "$icon" ]; then icon_drawing=on; else icon_drawing=off; fi
        sketchybar --add item "workspace.$sid" left \
          --set "workspace.$sid" icon="$icon" icon.drawing="$icon_drawing" icon.font="JetBrainsMono Nerd Font:Regular:14.0" \
            icon.color=0xffa9b1d6 icon.highlight_color=0xffc0caf5 icon.padding_right=4 \
            label="$name" \
            label.color=0xffa9b1d6 label.highlight_color=0xffc0caf5 \
            label.width=dynamic label.align=center label.padding_left=0 label.padding_right=0 \
            padding_left=8 padding_right=8 \
            background.color=0xff30364d background.border_width=0 background.corner_radius=6 \
            background.height=20 background.drawing=off \
            click_script="/opt/homebrew/bin/aerospace workspace $sid"
      done

      # Poll for window moves and closures, and update immediately on a workspace switch.
      sketchybar --add item workspace_refresh left \
        --set workspace_refresh drawing=off updates=on update_freq=3 \
          script="/bin/bash ${./sketchybar-workspaces.sh}" \
        --subscribe workspace_refresh aerospace_workspace_change

      sketchybar --add item front_app center \
        --set front_app icon.drawing=off label.padding_left=8 label.padding_right=8 \
          script='/etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" label="$INFO"' \
        --subscribe front_app front_app_switched

      sketchybar --add item clock right \
        --set clock icon.drawing=off label.color=0xffc0caf5 label.padding_right=8 update_freq=30 \
          script='/etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" label="$(date "+%H:%M")"'

      sketchybar --add item date right \
        --set date icon.drawing=off label.font="SF Pro:Bold:13.0" \
          label.color=0xffc0caf5 update_freq=30 \
          script='/etc/profiles/per-user/tobias.taschenberger/bin/sketchybar --set "$NAME" label="$(date "+%a %d.%m")"'

      sketchybar --add item battery right \
        --set battery icon.font="JetBrainsMono Nerd Font:Regular:14.0" \
          icon.color=0xff7aa2f7 icon.padding_left=8 icon.padding_right=5 \
          label.drawing=on label.color=0xffc0caf5 label.padding_right=8 \
          update_freq=60 \
          script="${batteryScript}" \
        --subscribe battery power_source_change system_woke

      sketchybar --add item volume right \
        --set volume icon.font="JetBrainsMono Nerd Font:Regular:14.0" \
          icon.color=0xff7aa2f7 icon.padding_left=8 icon.padding_right=5 \
          label.color=0xffc0caf5 label.padding_right=4 update_freq=30 \
          script="${volumeScript}" \
        --subscribe volume volume_change system_woke

      # Leave a gap between the status items and the privacy indicators.
      sketchybar --add item privacy_gap right \
        --set privacy_gap width=8 icon.drawing=off label.drawing=off \
          padding_left=0 padding_right=0

      # Show when any process is using an audio input stream.
      sketchybar --add item microphone right \
        --set microphone icon='󰍬' icon.font="JetBrainsMono Nerd Font:Regular:14.0" \
          icon.color=0xffff9e64 label.drawing=off drawing=off updates=on \
          update_freq=3 script="${microphoneScript}"

      sketchybar --add item camera right \
        --set camera icon='󰄀' icon.font="JetBrainsMono Nerd Font:Regular:14.0" \
          icon.color=0xff9ece6a label.drawing=off drawing=off updates=on \
          update_freq=3 script="${cameraScript}"

      sketchybar --add bracket workspace_section '/workspace\..*/' \
        --add bracket app_section front_app \
        --add bracket status_section clock date battery volume \
        --add bracket privacy_section microphone camera \
        --set '/.*_section/' background.color=0xff24283b \
          background.border_color=0xff414868 background.border_width=1 \
          background.corner_radius=8 background.height=28

      # Initialize the items before the first workspace switch.
      sketchybar --update
    '';
  };

  home.username = "tobias.taschenberger";
  home.homeDirectory = "/Users/tobias.taschenberger";
  home.stateVersion = "24.11";

  programs.home-manager.enable = true;

  home.packages = [
    todoApp
    pkgs.glab
    pkgs.docker-client
    pkgs.awscli2
    pkgs.bash
    pkgs.curl
    pkgs.git
    pkgs.kubectl
    pkgs.k9s
    pkgs.python3
    pkgs.uv
  ];

  # Point Docker CLI at Rancher Desktop's Docker-compatible socket.
  home.sessionVariables.DOCKER_HOST = "unix://$HOME/.rd/docker.sock";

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
      # Reset nix-git's built-in "osxkeychain" helper (from its etc/gitconfig)
      # and use Apple's helper from the Command Line Tools instead.
      credential.helper = [
        ""
        "/Library/Developer/CommandLineTools/usr/libexec/git-core/git-credential-osxkeychain"
      ];
      credential."https://gitlabci.exxeta.info".helper = [
        ""
        "!${pkgs.glab}/bin/glab auth git-credential"
      ];
    };
  };

  # Cache SSH key passphrase in the macOS keychain: enter it once, then
  # it's loaded into the launchd ssh-agent and survives reboots.
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings."*" = {
      addKeysToAgent = "yes";
      IgnoreUnknown = "UseKeychain";
      UseKeychain = "yes";
    };
  };

  # gh + its git credential helper (replaces `gh auth setup-git`, which
  # can't write to the read-only, home-manager-managed git config).
  # gitCredentialHelper is on by default and adds the github.com /
  # gist.github.com helpers, resetting osxkeychain for those hosts only.
  # Auth tokens stay in hosts.yml / keychain via `gh auth login`.
  programs.gh = {
    enable = true;
    gitCredentialHelper.enable = true;
    settings = {
      git_protocol = "https";
      aliases.co = "pr checkout";
    };
  };
  # config.yml was created by gh before home-manager managed it.
  xdg.configFile."gh/config.yml".force = true;

  # Out-of-store symlink so nvim config can be edited without rebuilding.
  # home-manager owns this symlink itself, so it won't conflict with
  # programs.neovim's own managed files under .config/nvim.
  xdg.configFile."nvim".source =
    config.lib.file.mkOutOfStoreSymlink "/Users/tobias.taschenberger/.dotfiles/config/nvim";
}
