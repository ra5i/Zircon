#!/bin/sh
set -e
dir=$(jbroot /etc/zircon-rc/clients)
bin=$(jbroot /usr/bin/zircon-rcd)
ok() { printf %s "$1" | grep -Eq '^[0-9a-f]{32}$'; }
case "$1" in
pair)
    ok "$2" || { echo "bad client id" >&2; exit 2; }
    mkdir -p "$dir"; chmod 700 "$(dirname "$dir")" "$dir"
    tmp="$dir/.$2.tmp"; umask 077
    head -c 32 > "$tmp"
    [ "$(wc -c < "$tmp" | tr -d ' ')" = 32 ] || { rm -f "$tmp"; echo "need 32 key bytes on stdin" >&2; exit 2; }
    mv "$tmp" "$dir/$2.key"; echo paired ;;
unpair)
    if [ -n "$2" ]; then ok "$2" || exit 2; rm -f "$dir/$2.key"; else rm -f "$dir"/*.key; fi
    echo unpaired ;;
list) ls "$dir" 2>/dev/null | sed -n 's/\.key$//p' ;;
stop) killall -USR1 zircon-rcd 2>/dev/null && echo "control stopped" || echo "zircon-rcd is not running" ;;
host) "$bin" host "${2:-status}" ;;
*) echo "usage: zircon-rcctl pair ID | unpair [ID] | list | stop | host on|off|status"; exit 2 ;;
esac
