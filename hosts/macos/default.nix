{ pkgs, ... }: {

      # GUI apps (e.g. T3 Code) don't inherit shell env; the corporate proxy's CA
      # must be visible to them. Bundle = nix CA bundle + exported corp root
      # (~/.config/ca-combined.pem, created by hand).
      launchd.user.envVariables.NODE_EXTRA_CA_CERTS = "/Users/tobias.taschenberger/.config/ca-combined.pem";

      imports = [
        ./homebrew.nix
      ];

      nixpkgs.config.allowUnfree = true;

      # romkatv_libgit2 (gitstatus -> powerlevel10k) fails with newer clang:
      # -Wincompatible-pointer-types is an error by default. Downgrade it.
      nixpkgs.overlays = [
        (final: prev: {
          gitstatus = prev.gitstatus.overrideAttrs (old: {
            buildInputs = map (d:
              if (d.pname or "") == "romkatv_libgit2" then
                d.overrideAttrs (o: {
                  env = (o.env or { }) // {
                    NIX_CFLAGS_COMPILE = "-Wno-error=incompatible-pointer-types";
                  };
                })
              else d) old.buildInputs;
          });
        })
      ];

      users.users."tobias.taschenberger".home = "/Users/tobias.taschenberger";
      # List packages installed in system profile. To search by name, run:
      # $ nix-env -qaP | grep wget
      environment.systemPackages = with pkgs;
        [ 
          vim
          git
          nodejs_24
          sketchybar
          jankyborders
	  awscli2
	  k3d
        ];

      fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];

      # Path mappings for homebrew needed (f.e. for podman)
      environment.systemPath = [
        "/opt/homebrew/bin"
        "/opt/homebrew/sbin"
      ];

      # Necessary for using flakes on this system.
      nix.settings.experimental-features = [ "nix-command flakes" ];

      system.primaryUser = "tobias.taschenberger";
      system.defaults.NSGlobalDomain = {
        # Replace the native menu bar with SketchyBar.
        _HIHideMenuBar = true;

        # Ctrl+Cmd + drag anywhere on a window to move it.
        NSWindowShouldDragOnGesture = true;

        # Disable automatic spell correction
	NSAutomaticSpellingCorrectionEnabled = false;

	# Disable automatic capitalization
	NSAutomaticCapitalizationEnabled = false;

	# Disable automatic dash substitution
	NSAutomaticDashSubstitutionEnabled = false;

	# Disable automatic period substitution
	NSAutomaticPeriodSubstitutionEnabled = false;

	# Disable automatic quote substitution
	NSAutomaticQuoteSubstitutionEnabled = false;

	# Enable key repeat instead of press-and-hold character popup
	ApplePressAndHoldEnabled = false;
      };

      # Enable alternative shell support in nix-darwin.
      # programs.fish.enable = true;

      # Set Git commit hash for darwin-version.
      # system.configurationRevision = self.rev or self.dirtyRev or null;

      # Used for backwards compatibility, please read the changelog before changing.
      # $ darwin-rebuild changelog
      system.stateVersion = 6;

      # The platform the configuration will be used on.
      nixpkgs.hostPlatform = "aarch64-darwin";
}
