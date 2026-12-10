#!/usr/bin/env bash
UDP_PORT="${UDP_PORT:-7400}"
BHTTP_PORT="8883"
DB_FILE="/root/udp/dispositivos.db"
BLK_FILE="/root/udp/bloqueados.db"

mkdir -p /root/udp
touch "$DB_FILE" "$BLK_FILE"

es_ip_valida() {
    local ip="$1"
    [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
    IFS='.' read -r o1 o2 o3 o4 <<< "$ip"
    for o in "$o1" "$o2" "$o3" "$o4"; do
        [ "$o" -ge 0 ] 2>/dev/null && [ "$o" -le 255 ] 2>/dev/null || return 1
    done
    return 0
}

aplicar_reglas_ip() {
    local accion="$1" # add o del
    local ip="$2"
    for p in "$BHTTP_PORT" "$UDP_PORT"; do
        iptables -D INPUT -s "$ip" -p tcp --dport "$p" -j DROP 2>/dev/null || true
        iptables -D INPUT -s "$ip" -p udp --dport "$p" -j DROP 2>/dev/null || true
        if [ "$accion" = "add" ]; then
            iptables -I INPUT 1 -s "$ip" -p tcp --dport "$p" -j DROP 2>/dev/null || true
            iptables -I INPUT 1 -s "$ip" -p udp --dport "$p" -j DROP 2>/dev/null || true
        fi
    done
}

guardar_bloqueo() {
    local ip="$1"
    local modelo="$2"
    grep -v "^${ip}|" "$BLK_FILE" > "${BLK_FILE}.tmp" 2>/dev/null || true
    printf "%s|%s|%s\n" "$ip" "$modelo" "$(date '+%Y-%m-%d %H:%M:%S')" >> "${BLK_FILE}.tmp"
    mv "${BLK_FILE}.tmp" "$BLK_FILE"
    aplicar_reglas_ip "add" "$ip"
}

quitar_bloqueo() {
    local ip="$1"
    grep -v "^${ip}|" "$BLK_FILE" > "${BLK_FILE}.tmp" 2>/dev/null || true
    mv "${BLK_FILE}.tmp" "$BLK_FILE"
    aplicar_reglas_ip "del" "$ip"
}

while true; do
    printf "\n=== BLOQUEAR / DESBLOQUEAR DISPOSITIVOS (UDP + BHTTP) ===\n"
    echo "  Dispositivos bloqueados actualmente:"
    if [ ! -s "$BLK_FILE" ]; then
        echo "    (Ninguno)"
    else
        awk -F'|' '{ printf "    - %-16s [%s] (%s)\n", $1, ($2==""?"Sin modelo":$2), $3 }' "$BLK_FILE"
    fi

    echo ""
    echo "  [B] Bloquear una IP manualmente"
    echo "  [M] Bloquear todas las IPs guardadas de un modelo (ej. Redmi Note 9 Pro)"
    echo "  [D] Desbloquear una IP"
    echo "  [T] Desbloquear TODOS los dispositivos"
    echo "  [0] Volver al menu"
    read -r -p "Elige una opcion: " op

    case "${op^^}" in
        B)
            read -r -p "Escribe la IP a bloquear: " ip
            ip="${ip// /}"
            if ! es_ip_valida "$ip"; then
                echo "  IP invalida."
                sleep 1
                continue
            fi
            mod="$(awk -F'|' -v target="$ip" '$1==target { $1=""; sub(/^\|/,""); print; exit }' "$DB_FILE")"
            [ -z "$mod" ] && mod="Modelo no asignado"
            guardar_bloqueo "$ip" "$mod"
            echo "  Bloqueada $ip [$mod] en puertos $BHTTP_PORT y $UDP_PORT."
            sleep 1
            ;;
        M)
            read -r -p "Nombre exacto o parte del modelo a bloquear: " filtro
            [ -z "$filtro" ] && continue
            total=0
            while IFS='|' read -r ip rest; do
                ip="$(echo "$ip" | xargs)"
                mod="$(echo "$rest" | xargs)"
                if es_ip_valida "$ip" && [[ "${mod,,}" == *"${filtro,,}"* ]]; then
                    guardar_bloqueo "$ip" "$mod"
                    total=$((total + 1))
                fi
            done < "$DB_FILE"
            echo "  Se bloquearon $total IP(s) coincidentes con '$filtro'."
            sleep 1
            ;;
        D)
            read -r -p "Escribe la IP a desbloquear: " ip
            ip="${ip// /}"
            if ! es_ip_valida "$ip"; then
                echo "  IP invalida."
                sleep 1
                continue
            fi
            quitar_bloqueo "$ip"
            echo "  Desbloqueada $ip."
            sleep 1
            ;;
        T)
            if [ -s "$BLK_FILE" ]; then
                while IFS='|' read -r ip _; do
                    ip="$(echo "$ip" | xargs)"
                    es_ip_valida "$ip" && aplicar_reglas_ip "del" "$ip"
                done < "$BLK_FILE"
                : > "$BLK_FILE"
            fi
            echo "  Todos los dispositivos han sido desbloqueados."
            sleep 1
            ;;
        0)
            break
            ;;
        *)
            echo "  Opcion no valida."
            sleep 1
            ;;
    esac
done