#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp -R pkgs update.sh "$tmp/"
cd "$tmp"
chmod -R u+w pkgs
unset QUBES_VERSION QUBES_OLD_VERSION USB_PROXY_MAJOR_VERSION QUBES_BRANCH

curl() {
  case "${!#}" in
    */releases\?*)
      [[ ${fail_api:-} != yes ]] || return 22
      echo '[{"tag_name":"v4.3.9"},{"tag_name":"v4.3.10"},{"tag_name":"v4.3.11-rc1"},
             {"tag_name":"v4.3.12","prerelease":true},{"tag_name":"v4x3.13"}]' ;;
    */tags\?*) echo '[{"name":"v4.2.8"},{"name":"v4.3.5-1"},{"name":"v4.3.20"}]' ;;
    *) return 1 ;;
  esac
}
nix() {
  echo "${!#}" >> refs
  if [[ ${missing_hash:-} == yes ]]; then
    echo '{}'
    return
  fi
  echo '{"hash":"sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="}'
}
export -f curl nix

if fail_api=yes bash update.sh; then
  exit 1
fi
[[ ! -e refs ]]
if missing_hash=yes bash update.sh; then
  exit 1
fi
cmp pkgs/qubes-core-qubesdb/default.nix "$OLDPWD/pkgs/qubes-core-qubesdb/default.nix"
bash update.sh > /dev/null
grep -Fq 'version = "4.3.10";' pkgs/qubes-core-qubesdb/default.nix
grep -Fq '/qubes-app-linux-usb-proxy/archive/refs/heads/release4.3.tar.gz' refs
grep -Fq '/qubes-video-companion/archive/refs/tags/v4.3.5-1.tar.gz' refs
QUBES_BRANCH='' bash update.sh > log
grep -Fq '/qubes-core-vchan-xen/archive/refs/tags/v4.2.8.tar.gz' refs
[[ $(grep -c 'No update' log) == 10 ]]
