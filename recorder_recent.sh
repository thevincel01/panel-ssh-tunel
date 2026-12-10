#!/usr/bin/env bash
UDP_PORT="${UDP_PORT:-7400}"
BHTTP_PORT="8883"
HIST_FILE="/root/udp/historial_conexiones.log"
while true; do
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    ss -tn 2>/dev/null | awk -v ts="$ts" -v bp=":${BHTTP_PORT}" '$1!="LISTEN" && $4~bp"$" { p=$5; gsub(/^\[::ffff:/,"",p); gsub(/::ffff:/,"",p); gsub(/\]$/,"",p); ip=p; if(match(p,/^([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+):[0-9]+$/,m)) ip=m[1]; else if(match(p,/^\[([^\]]+)\]:[0-9]+$/,m)) ip=m[1]; else sub(/:[^:]+$/,"",ip); if(ip!="" && ip!="0.0.0.0" && ip!="127.0.0.1" && ip!="::" && ip!="::1") printf "%s|BHTTP|%s\n",ts,ip }' >> "$HIST_FILE"
    ss -un 2>/dev/null | awk -v ts="$ts" -v up=":${UDP_PORT}" '$4~up"$" { p=$5; gsub(/^\[::ffff:/,"",p); gsub(/::ffff:/,"",p); gsub(/\]$/,"",p); ip=p; if(match(p,/^([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+):[0-9]+$/,m)) ip=m[1]; else if(match(p,/^\[([^\]]+)\]:[0-9]+$/,m)) ip=m[1]; else sub(/:[^:]+$/,"",ip); if(ip!="" && ip!="0.0.0.0" && ip!="127.0.0.1" && ip!="::" && ip!="::1") printf "%s|UDP|%s\n",ts,ip }' >> "$HIST_FILE"
    [ "$(wc -l < "$HIST_FILE" 2>/dev/null || echo 0)" -gt 3000 ] && tail -n 1500 "$HIST_FILE" > "${HIST_FILE}.tmp" && mv "${HIST_FILE}.tmp" "$HIST_FILE"
    sleep 2
done