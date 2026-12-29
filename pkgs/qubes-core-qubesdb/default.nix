{callPackage, rev ? null}:
callPackage ./generic.nix {
  version = "4.3.4";
  hash = "sha256-JXB4HChd96jaG4V58VqlYFUNaKHZ7lDF4xEVoW7l+dY=";
  inherit rev;
}
