{callPackage, rev ? null}:
callPackage ./generic.nix {
  version = "4.3.22";
  hash = "sha256-FgS2RTNf89lkvSG2Y+ZpXo26Ff+thFsMrXM+kj8WaFY=";
  inherit rev;
}
