{
  config,
  pkgs,
  ...
}: {
  # The CLI edits `secrets/secrets.yaml`, which needs the age key below. Without
  # it, secrets still decrypt at boot but there is no way to add or rotate one
  # on the host short of `nix run nixpkgs#sops`.
  environment.systemPackages = [pkgs.sops];

  sops = {
    defaultSopsFile = ../../secrets/secrets.yaml;
    # Derived from the account instead of repeating the path, so changing the
    # user's home directory cannot leave sops pointed at a directory that no
    # longer exists.
    age.keyFile = "${config.users.users.main.home}/.config/sops/age/keys.txt";

    secrets.github_token = {
      owner = "root";
      group = "root";
      mode = "0400";
    };

    templates."nix-access-tokens" = {
      content = ''
        access-tokens = github.com=${config.sops.placeholder.github_token}
      '';
      owner = "root";
      group = "root";
      mode = "0440";
    };
  };

  nix.extraOptions = ''
    !include ${config.sops.templates."nix-access-tokens".path}
  '';
}
