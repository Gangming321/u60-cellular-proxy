#!/bin/sh
cellular_proxy_wanted() { [ "$(cat /data/u60-admin/cellular-proxy 2>/dev/null || echo 1)" = 1 ]; }
cellular_proxy_active() {
 [ "$(cat /data/u60-admin/mode 2>/dev/null || echo cellular)" = cellular ] || return 1
 case "$(cat /data/u60-admin/egress-mode 2>/dev/null || echo direct)" in
  direct) cellular_proxy_wanted;;
  *) return 1;;
 esac
}
