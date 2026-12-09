# Sourced by the Nix command wrappers and the Qubes update scripts.
#
# update-proxy-configs writes the Qubes updates proxy address to
# /run/qubes/nix-proxy when the qube uses the updates proxy, and removes it
# otherwise. Export it in the usual lower- and uppercase variables unless the
# caller already chose a proxy.
if [ -z "${http_proxy:-}${https_proxy:-}${all_proxy:-}${HTTP_PROXY:-}${HTTPS_PROXY:-}${ALL_PROXY:-}" ] &&
  [ -r /run/qubes/nix-proxy ] &&
  read -r qubes_nix_proxy < /run/qubes/nix-proxy &&
  [ -n "$qubes_nix_proxy" ]; then
  export http_proxy="$qubes_nix_proxy" https_proxy="$qubes_nix_proxy" all_proxy="$qubes_nix_proxy"
  export HTTP_PROXY="$qubes_nix_proxy" HTTPS_PROXY="$qubes_nix_proxy" ALL_PROXY="$qubes_nix_proxy"
  # Local services such as a qrexec-forwarded binary cache stay direct.
  export no_proxy="${no_proxy:-${NO_PROXY:-127.0.0.1,localhost}}"
  export NO_PROXY="${NO_PROXY:-$no_proxy}"
fi
unset qubes_nix_proxy
