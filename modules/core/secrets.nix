{config, ...}: {
  sops = {
    defaultSopsFile = ../../secrets/secrets.yaml;
    age.keyFile = "/home/main/.config/sops/age/keys.txt";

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
