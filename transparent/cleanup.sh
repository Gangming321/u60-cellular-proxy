#!/bin/sh
while ip -4 rule del priority 1300 from 192.168.130.0/24 iif br-lan table 32301 2>/dev/null; do :; done
ip -4 route flush table 32301 2>/dev/null || true
iptables -D FORWARD -j U60C_FWD 2>/dev/null || true
iptables -F U60C_FWD 2>/dev/null || true
iptables -X U60C_FWD 2>/dev/null || true
iptables -t mangle -D FORWARD -o u60cell0 -p tcp --tcp-flags SYN,RST SYN -m comment --comment u60-cellular-transparent -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
ip6tables -D FORWARD -i br-lan -j U60C_NO6 2>/dev/null || true
ip6tables -F U60C_NO6 2>/dev/null || true
ip6tables -X U60C_NO6 2>/dev/null || true
