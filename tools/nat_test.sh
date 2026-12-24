#!/usr/bin/env bash
# Tests wire/meet behind home routers: network namespaces with nftables, the meet server program, a
# host and a player. Needs no root rights (user namespaces), nft and ip. About a minute.
#
#   tools/nat_test.sh            all cases
#   tools/nat_test.sh relay      only the cases whose name has "relay" in it
#
#   net   a bridge, the internet: 198.51.100.0/24 and 2001:db8::/64
#   meet  the meet server, .10 and ::10
#   gwa   a router, .21, with a1 and a2 (192.168.1.2 and .3) behind it
#   gwb   a router, .22, with b1 behind it: 192.168.1.2 too, as homes tend to use the same addresses
#   pub   a computer without a router, .30
#   six   one with only IPv6, ::40
#
# Kinds of router:
#   cone    one port for one socket whatever it talks to; lets in only what was sent to. The most common
#   open    the same, and lets in everything (a forwarded port, UPnP, "full cone")
#   sym     another random port for each address talked to (mobile carriers, some companies)
#   shut    UDP to nothing but the meet server
set -euo pipefail
cd "$(dirname "$0")/.."
out=${NAT_TEST_DIR:-tmp/nat_test}
if [ -z "${NAT_TEST_INSIDE:-}" ]; then
	mkdir -p "$out"
	odin build wire/meetd -o:speed -vet -strict-style -out:"$out/meetd"
	odin build wire/meet/nat -o:speed -vet -strict-style -out:"$out/peer"
	# A process namespace too: all that was started ends with the script.
	NAT_TEST_INSIDE=1 exec unshare --user --map-root-user --net --mount --pid --fork --mount-proc --kill-child "$0" "$@"
fi
mount -t tmpfs none /run
in_ns() { local ns=$1; shift; ip netns exec "$ns" "$@"; }

# Network -----------------------------------------------------------------------------------------

for ns in net meet gwa gwb a1 a2 b1 pub six; do ip netns add $ns; in_ns $ns ip link set lo up; done
# No wait for duplicate address detection, or the first packets have no source address.
for ns in meet six; do in_ns $ns sh -c 'echo 0 > /proc/sys/net/ipv6/conf/default/accept_dad'; done
in_ns net ip link add br0 type bridge
in_ns net ip link set br0 up
out_link() { # namespace, IPv4 or -, IPv6 or -
	ip link add "p$1" netns net type veth peer name out netns "$1"
	in_ns net ip link set "p$1" master br0 up
	in_ns "$1" ip link set out up
	[ "$2" = - ] || in_ns "$1" ip addr add "$2/24" dev out
	[ "$3" = - ] || in_ns "$1" ip addr add "$3/64" dev out nodad
}
home() { # router, then its computers
	local gw=$1 n=2; shift
	in_ns "$gw" ip link add in type bridge
	in_ns "$gw" ip addr add 192.168.1.1/24 dev in
	in_ns "$gw" ip link set in up
	in_ns "$gw" sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward'
	for pc in "$@"; do
		ip link add "p$pc" netns "$gw" type veth peer name out netns "$pc"
		in_ns "$gw" ip link set "p$pc" master in up
		in_ns "$pc" ip addr add "192.168.1.$n/24" dev out
		in_ns "$pc" ip link set out up
		in_ns "$pc" ip route add default via 192.168.1.1
		n=$((n + 1))
	done
}
out_link meet 198.51.100.10 2001:db8::10
out_link gwa 198.51.100.21 -
out_link gwb 198.51.100.22 -
out_link pub 198.51.100.30 -
out_link six - 2001:db8::40
home gwa a1 a2
home gwb b1

router() { # namespace, kind
	local how="masquerade" open="" shut=""
	case $2 in
	cone) ;;
	open) open='iifname "out" meta l4proto udp dnat to 192.168.1.2' ;;
	sym) how="masquerade fully-random" ;;
	shut) shut='oifname "out" meta l4proto udp ip daddr != 198.51.100.10 drop' ;;
	*) echo "no such router: $2" >&2; exit 2 ;;
	esac
	in_ns "$1" nft -f - <<-RULES
		flush ruleset
		table ip home {
			chain c_pre { type nat hook prerouting priority dstnat; $open; }
			chain c_post { type nat hook postrouting priority srcnat; oifname "out" $how; }
			chain c_forward {
				type filter hook forward priority filter; policy accept;
				$shut
				iifname "out" ct state new ct status & dnat == 0 drop
			}
			chain c_input { type filter hook input priority filter; policy accept; iifname "out" ct state new drop; }
		}
	RULES
}
# The router restarts, as far as its table of open ports goes: Linux forgets the ports of an
# interface that goes down. With `sym` the same socket then gets another port.
restart() { in_ns "$1" ip link set out down; sleep 0.2; in_ns "$1" ip link set out up; }

# Cases -------------------------------------------------------------------------------------------

"$out/meetd" -new-key -key:/run/meet.key >/run/key.txt
public=$(grep -oE '[0-9a-f]{64}' /run/key.txt)
meetd=0
meet_start() { # flags
	[ $meetd = 0 ] || { kill $meetd; wait $meetd || true; }
	ip netns exec meet "$out/meetd" -key:/run/meet.key "$@" >>/run/meetd.txt 2>&1 &
	meetd=$!
	sleep 0.3
}
failed=0
ncases=0
only=${1:-}
# name, host's place, player's place, router a, router b, what the player's line must match, and
# maybe the router to restart after 3 s, when the player talks, or -, or, with "first ", before the
# player joins; and the server's flags
run() {
	local seconds=1 name=$1 host=$2 player=$3 want=$6 bounce=${7:--} flags=${8:-} server=198.51.100.10 line room="" hp
	[[ $name == *"$only"* ]] || return 0
	ncases=$((ncases + 1))
	router gwa "$4"
	router gwb "$5"
	restart gwa # nothing left of the case before
	restart gwb
	meet_start $flags
	: >/run/host.txt
	ip netns exec "$host" "$out/peer" host $server:7850 "$public" >/run/host.txt 2>&1 &
	hp=$!
	for _ in $(seq 100); do
		room=$(sed -n 's/^room //p' /run/host.txt)
		[ -z "$room" ] || break
		sleep 0.05
	done
	[ "$player" != six ] || server='[2001:db8::10]'
	case $bounce in
	-) ;;
	first\ *) restart "${bounce#first }" ;;
	*) seconds=8; (sleep 3; restart "$bounce") & ;;
	esac
	line=$(ip netns exec "$player" timeout 40 "$out/peer" join "$server:7850" "$public" "${room:-none}" $seconds 2>&1) || true
	kill $hp; wait $hp 2>/dev/null || true
	if [[ $line =~ $want ]]; then echo "PASS $name: $line"; else
		echo "FAIL $name: \"$line\", not \"$want\"; host: $(tr '\n' ' ' </run/host.txt)"
		failed=$((failed + 1))
	fi
}
A='198\.51\.100\.21' # router a, as others see it
R='^relay 198\.51\.100\.10 '
run "no router, cone"              pub b1 cone cone '^direct 198\.51\.100\.30 '
run "cone, no router"              a1 pub cone cone "^direct $A "
run "cone, cone"                   a1 b1 cone cone "^direct $A "
run "open, symmetric"              a1 b1 open sym "^direct $A "
run "symmetric, open"              a1 b1 sym open "^direct $A "
run "symmetric, no router"         a1 pub sym cone "^direct $A "
run "one home, cone"               a1 a2 cone cone '^direct 192\.168\.1\.2 '
run "one home, symmetric"          a1 a2 sym cone '^direct 192\.168\.1\.2 '
run "cone, symmetric: relay"       a1 b1 cone sym "$R"
run "symmetric, cone: relay"       a1 b1 sym cone "$R"
run "symmetric, symmetric: relay"  a1 b1 sym sym "$R"
run "shut, cone: relay"            a1 b1 shut cone "$R"
run "IPv4, IPv6: relay"            a1 six cone cone '^relay 2001:db8::10 '
run "relay, the player's router restarts" a1 b1 sym sym "$R" gwb
run "relay, the host's router restarts"   a1 b1 sym sym "$R" gwa
run "the host's router restarts, then a player joins" a1 b1 sym open "^direct $A " "first gwa"
run "no relay: no path"            a1 b1 sym sym '^no path$' - -no-relay
run "no relay, cone, cone"         a1 b1 cone cone "^direct $A " - -no-relay
kill $meetd; wait $meetd || true
if grep -vE '^(meetd: (on port|stopped|[0-9]+ rooms)|wire: cipher)' /run/meetd.txt; then echo "FAIL: the lines above are from meetd"; failed=$((failed + 1)); fi
[ $failed = 0 ] && [ $ncases -gt 0 ] && echo "nat_test: PASS $ncases cases" || { echo "nat_test: FAIL $failed of $ncases cases"; exit 1; }
