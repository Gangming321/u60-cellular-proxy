#!/bin/sh
set -u
. /data/u60-cellular-proxy/transparent/state.sh
while :; do
 upstream=$(cat /data/u60-admin/mode 2>/dev/null || echo cellular)
 em=$(cat /data/u60-admin/egress-mode 2>/dev/null || echo direct)
 active=0;[ "$em" = direct ] && cellular_proxy_active && active=1
 expected="$upstream:$em:$active"
 if [ "$active" = 1 ]; then dev=u60cell0; elif [ "$upstream" = wifi ]; then dev=u60sta0; else dev=rmnet_data0; fi
 if [ "$(cat /tmp/u60-cellular-applied 2>/dev/null)" != "$expected" ] ||
    grep -q '^0$' /proc/sys/net/ipv6/conf/*/disable_ipv6 ||
    ! ip -4 rule show | grep -q '1300:.*lookup 32301' ||
    ! ip -4 route show table 32301 | grep -q "default.*dev $dev.*metric 10" ||
    ! iptables -C FORWARD -j U60C_FWD 2>/dev/null ||
    ! ip6tables -C FORWARD -i br-lan -j U60C_NO6 2>/dev/null ||
    ! ip6tables -C OUTPUT -o br-lan -p ipv6-icmp --icmpv6-type router-advertisement -m comment --comment u60-downstream-ipv4-only -j DROP 2>/dev/null ||
    [ "$(uci -q get dhcp.lan.ra)" != disabled ] ||
    [ "$(uci -q get dhcp.lan.dhcpv6)" != disabled ] ||
    [ "$(uci -q get dhcp.lan.ndp)" != disabled ]; then
  sh /data/u60-cellular-proxy/transparent/apply.sh || logger -t u60-cellular 'Routing repair failed'
 fi
 sleep 15
done
