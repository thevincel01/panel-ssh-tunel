#!/usr/bin/env bash
source /usr/local/bin/animaciones.sh 2>/dev/null || true

hf="/root/udp/historial_conexiones.log"
db="/root/udp/dispositivos.db"
udp_p="${UDP_PORT:-7400}"
ts="$(date '+%Y-%m-%d %H:%M:%S')"
mkdir -p /root/udp
touch "$hf" "$db"

(
  ss -tn 2>/dev/null | while read -r _ _ _ le pe _; do
    case "$le" in *:8883)
      ip="${pe%:*}"; ip="${ip#[}"; ip="${ip%]}"; ip="${ip##*::ffff:}"
      case "$ip" in ""|"0.0.0.0"|"127.0.0.1"|"::"|"::1") ;; *) printf "%s|BHTTP|%s\n" "$ts" "$ip" >> "$hf" ;; esac
    esac
  done

  ss -un 2>/dev/null | while read -r _ _ _ le pe _; do
    case "$le" in *:"$udp_p")
      ip="${pe%:*}"; ip="${ip#[}"; ip="${ip%]}"; ip="${ip##*::ffff:}"
      case "$ip" in ""|"0.0.0.0"|"127.0.0.1"|"::"|"::1") ;; *) printf "%s|UDP|%s\n" "$ts" "$ip" >> "$hf" ;; esac
    esac
  done
  sleep 1.1
) &
pid_scan=$!
if declare -f anim_spinner >/dev/null 2>&1; then
    anim_spinner "Escaneando conexiones UDP (:7400) y BHTTP (:8883)..." "$pid_scan"
else
    wait "$pid_scan" 2>/dev/null || true
fi

if declare -f anim_banner >/dev/null 2>&1; then
    anim_banner "ULTIMOS DISPOSITIVOS (UDP + BHTTP)"
else
    printf "\n=== ULTIMOS DISPOSITIVOS CONECTADOS (UDP + BHTTP) ===\n"
fi

if [ ! -s "$hf" ]; then
  echo "  Sin registros recientes en :8883 ni :$udp_p."
else
  python3 - <<'PY_OUT'
from pathlib import Path
m = {}
for l in Path("/root/udp/dispositivos.db").read_text(errors="ignore").splitlines():
    if "|" in l and not l.strip().startswith("#"):
        k, v = l.split("|", 1)
        m[k.strip()] = v.strip()
seen, order = {}, []
for l in Path("/root/udp/historial_conexiones.log").read_text(errors="ignore").splitlines():
    p = l.strip().split("|")
    if len(p) >= 3:
        k = p[1].strip() + "|" + p[2].strip()
        seen[k] = p[0].strip()
        if k in order:
            order.remove(k)
        order.append(k)
for k in reversed(order[-25:]):
    pr, ip = k.split("|", 1)
    mod = m.get(ip, "Modelo no asignado")
    print(f"  [{seen[k]}] {pr:<5} {ip:<16} --> [{mod}]")
PY_OUT
fi

echo ""
read -r -p "Presiona Enter para continuar..." _