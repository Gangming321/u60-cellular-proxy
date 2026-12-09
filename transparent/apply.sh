#!/bin/sh
set -eu
. /data/u60-cellular-proxy/transparent/state.sh
mkdir /tmp/u60-cellular-route.lock 2>/dev/null || exit 0
trap 'rmdir /tmp/u60-cellular-route.lock' EXIT
# User requested IPv4-only operation for the entire U60, including its own uplinks.
for flag in /proc/sys/net/ipv6/conf/*/disable_ipv6; do
 [ "$(cat "$flag")" = 1 ] || echo 1 > "$flag"
done
upstream=$(cat /data/u60-admin/mode 2>/dev/null || echo cellular)
em=$(cat /data/u60-admin/egress-mode 2>/dev/null || echo direct)
active=0; [ "$em" = direct ] && cellular_proxy_active && active=1
ip -4 route replace blackhole default metric 999 table 32301
for net in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/4 240.0.0.0/4; do
 ip -4 route replace throw "$net" table 32301
done
ip -4 route del default metric 10 table 32301 2>/dev/null || true
if [ "$active" = 1 ]; then
 if ip link show u60cell0 >/dev/null 2>&1; then
  ip link set u60cell0 mtu 1400 up
  echo 0 > /proc/sys/net/ipv4/conf/u60cell0/rp_filter
  ip -4 route replace default dev u60cell0 metric 10 table 32301
 fi
elif [ "$upstream" = wifi ]; then
 gw=$(cat /tmp/u60-admin/gateway 2>/dev/null || true)
 if [ -n "$gw" ] && ip link show u60sta0 >/dev/null 2>&1; then
  ip -4 route replace default via "$gw" dev u60sta0 onlink metric 10 table 32301
 fi
else
 # Obtain the actual modem gateway rather than assuming a subnet or address.
 gw=$(ip -4 route show default dev rmnet_data0 | awk '/via/ {print $3;exit}')
 if [ -n "$gw" ]; then ip -4 route replace default via "$gw" dev rmnet_data0 onlink metric 10 table 32301; fi
fi
ip -4 rule show | grep -q '1300:.*from 192.168.130.0/24.*iif br-lan.*lookup 32301' || ip -4 rule add priority 1300 from 192.168.130.0/24 iif br-lan table 32301
iptables -N U60C_FWD 2>/dev/null || true
iptables -F U60C_FWD
iptables -A U60C_FWD -i br-lan -o u60cell0 -s 192.168.130.0/24 -j ACCEPT
iptables -A U60C_FWD -i u60cell0 -o br-lan -d 192.168.130.0/24 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
if [ "$active" = 0 ] && [ "$em" = direct ]; then
 if [ "$upstream" = wifi ]; then out=u60sta0; else out=rmnet_data0; fi
 iptables -A U60C_FWD -i br-lan -o "$out" -s 192.168.130.0/24 -j ACCEPT
 iptables -A U60C_FWD -i "$out" -o br-lan -d 192.168.130.0/24 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
fi
# Explicitly prevent fallback to the other upstream or around the selected proxy.
iptables -A U60C_FWD -i br-lan -o rmnet_data0 -s 192.168.130.0/24 -j REJECT
iptables -A U60C_FWD -i br-lan -o u60sta0 -s 192.168.130.0/24 -j REJECT
iptables -C FORWARD -j U60C_FWD 2>/dev/null || iptables -I FORWARD 1 -j U60C_FWD
iptables -t nat -C POSTROUTING -s 192.168.130.0/24 -o u60sta0 -m comment --comment u60-native-wifi -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -s 192.168.130.0/24 -o u60sta0 -m comment --comment u60-native-wifi -j MASQUERADE
for out in u60cell0 u60sta0; do
 iptables -t mangle -C FORWARD -o "$out" -p tcp --tcp-flags SYN,RST SYN -m comment --comment u60-cellular-transparent -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || iptables -t mangle -I FORWARD 1 -o "$out" -p tcp --tcp-flags SYN,RST SYN -m comment --comment u60-cellular-transparent -j TCPMSS --clamp-mss-to-pmtu
done
ip6tables -N U60C_NO6 2>/dev/null || true
ip6tables -F U60C_NO6
ip6tables -A U60C_NO6 -j REJECT --reject-with icmp6-adm-prohibited
ip6tables -C FORWARD -i br-lan -j U60C_NO6 2>/dev/null || ip6tables -I FORWARD 1 -i br-lan -j U60C_NO6
printf '%s:%s:%s' "$upstream" "$em" "$active" > /tmp/u60-cellular-applied

# Do not advertise an IPv6 default router to IPv4-only downstream clients.
ip6tables -C OUTPUT -o br-lan -p ipv6-icmp --icmpv6-type router-advertisement -m comment --comment u60-downstream-ipv4-only -j DROP 2>/dev/null || ip6tables -I OUTPUT 1 -o br-lan -p ipv6-icmp --icmpv6-type router-advertisement -m comment --comment u60-downstream-ipv4-only -j DROP

# Firmware restores LAN IPv6 server settings after a modem reconnect; enforce the requested downstream policy.
if [ "$(uci -q get dhcp.lan.ra)" != disabled ] || [ "$(uci -q get dhcp.lan.dhcpv6)" != disabled ] || [ "$(uci -q get dhcp.lan.ndp)" != disabled ]; then
 uci set dhcp.lan.ra=disabled
 uci set dhcp.lan.dhcpv6=disabled
 uci set dhcp.lan.ndp=disabled
 uci commit dhcp
 /etc/init.d/odhcpd reload
fi
