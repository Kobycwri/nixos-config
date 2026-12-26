# Weekly collection of generations older than 30 days.
# Background: docs/core.md
_: {
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
}
