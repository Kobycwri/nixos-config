# Store maintenance: weekly collection of generations older than 30 days.
# `nix.optimise` in modules/core/default.nix deduplicates paths; this only
# deletes generations.
_: {
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
}
