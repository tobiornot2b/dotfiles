let
  user1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ6yNUxV27Kg/MucDGJEE7GMySzNLvH7HK98DgX4gJY1";
  macbook = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ6hDIfFCmsCmX8dj+9CsZJpwYrJ2TohSkyL8IQnfxeU";
  contabo_server = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE1GhgdpQvvo5RCrDsZurua5yfKDMg64fQbZ4HYq5pdG";
  users = [ user1 macbook ];
  hosts = [ contabo_server ];
in
{
  "secret1.age".publicKeys = [ user1 ];
  "contabo-server/apps.env.age".publicKeys = hosts ++ users;
  "contabo-server/restic-s3.env.age".publicKeys = hosts ++ users;
  "contabo-server/restic-password.age".publicKeys = hosts ++ users;
  "contabo-server/rclone-gdrive.conf.age".publicKeys = hosts ++ users;
  "contabo-server/telegram.env.age".publicKeys = hosts ++ users;
  "contabo-server/gh-token-tobiornot2b.age".publicKeys = hosts ++ users;
  "contabo-server/gh-token-omtomedical.age".publicKeys = hosts ++ users;

  # SSH host keys, stored for reinstalls only (nixos-anywhere --extra-files).
  # The server cannot use these itself, so it is deliberately not a recipient.
  "contabo-server/ssh-host-key.age".publicKeys = users;
  "contabo-server/initrd-ssh-host-key.age".publicKeys = users;
}
