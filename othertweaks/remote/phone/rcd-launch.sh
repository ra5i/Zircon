#!/bin/sh
bin=$(jbroot /usr/bin)
app=$(jbroot /Applications/ZirconRC.app)
keep() {
    sleep 15
    while [ -d "$app" ]; do
        seen=$("$bin/uicache" -l 2>/dev/null)
        case "$seen" in
        "" | *"com.ra5i.zircon-rc :"*) ;;
        *) "$bin/uicache" -p "$app" >/dev/null 2>&1 ;;
        esac
        sleep 60
    done
}
keep </dev/null >/dev/null 2>&1 &
dog=$!
trap 'kill $dog 2>/dev/null; exit 0' TERM INT
"$bin/zircon-rcd" | while read -r id key; do
    case "$key" in "" | *[!0-7\\]*) continue ;; esac
    printf "$key" | "$bin/zircon-rcctl" pair "$id" >/dev/null
done
kill $dog 2>/dev/null
