{ pkgs, nixos }:
let
  inherit (nixos) config;
  wrappers = config.system.build.qubesNixProxyWrappers;
  networkingAgent = config.services.qubes.core.networkingPackage;
in
assert !(pkgs.lib.hasInfix "alias nix" config.environment.interactiveShellInit);
pkgs.runCommand "qubes-nix-proxy-check" { } ''
  # Exercise the proxy environment snippet, substituting only the runtime
  # file written by update-proxy-configs.
  cp ${../modules/qubes/nix-proxy-env.sh} ./nix-proxy-env.sh
  substituteInPlace ./nix-proxy-env.sh \
    --replace-fail /run/qubes/nix-proxy "$PWD/nix-proxy"
  proxy_vars='http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY no_proxy NO_PROXY'
  show() {
    env -i "$@" ${pkgs.bash}/bin/bash -euc '. ./nix-proxy-env.sh; for v in '"$proxy_vars"'; do echo "$v=''${!v-unset}"; done'
  }
  fail() { echo "FAIL: $1" >&2; cat result >&2; exit 1; }

  show > result
  grep -qx 'all_proxy=unset' result || fail 'proxy set without the runtime file'

  : > nix-proxy
  show > result
  grep -qx 'all_proxy=unset' result || fail 'proxy set from an empty runtime file'

  echo http://127.0.0.1:8082/ > nix-proxy
  show > result
  for v in http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY; do
    grep -qx "$v=http://127.0.0.1:8082/" result || fail "$v not set to the updates proxy"
  done
  grep -qx 'no_proxy=127.0.0.1,localhost' result || fail 'no_proxy default'
  grep -qx 'NO_PROXY=127.0.0.1,localhost' result || fail 'NO_PROXY default'

  show HTTPS_PROXY=http://user.proxy:3128 > result
  grep -qx 'HTTPS_PROXY=http://user.proxy:3128' result || fail 'explicit proxy overridden'
  grep -qx 'all_proxy=unset' result || fail 'updates proxy mixed into an explicit proxy'

  show NO_PROXY=cache.example > result
  grep -qx 'no_proxy=cache.example' result || fail 'explicit NO_PROXY overridden'
  grep -qx 'NO_PROXY=cache.example' result || fail 'explicit NO_PROXY overridden'

  # The wrappers source the snippet and exec the unwrapped binaries.
  for name in nix nix-build nix-env nix-instantiate nix-shell nix-store nixos-rebuild; do
    test -x ${wrappers}/bin/$name || fail "missing $name wrapper"
    grep -Fq ${../modules/qubes/nix-proxy-env.sh} ${wrappers}/bin/$name || fail "$name wrapper does not load the proxy"
    ! grep -Fq ${wrappers}/bin ${wrappers}/bin/$name || fail "$name wrapper calls itself"
    test "$(readlink -f ${config.system.path}/bin/$name)" = ${wrappers}/bin/$name ||
      fail "$name in the system path is not the wrapper"
  done
  test ! -e ${wrappers}/bin/nix-daemon || fail 'nix-daemon must not be wrapped'
  ${wrappers}/bin/nix --version > /dev/null
  ${wrappers}/bin/nix-build --version | grep -q '^nix-build ' || fail 'nix-build wrapper lost its argv[0]'

  # Static check of the generated update-proxy-configs: it maintains the
  # runtime file and the daemon proxy, and clears both when disabled.
  upc=${networkingAgent}/lib/qubes/update-proxy-configs
  grep -q '> /run/qubes/nix-proxy' $upc || fail 'update-proxy-configs does not write the runtime file'
  grep -q 'rm -f /run/qubes/nix-proxy' $upc || fail 'update-proxy-configs does not remove the runtime file'
  grep -q 'Environment="no_proxy=127.0.0.1,localhost"' $upc || fail 'nix-daemon no_proxy'
  grep -q 'try-restart nix-daemon' $upc || fail 'nix-daemon restart'

  touch "$out"
''
