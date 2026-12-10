#!/usr/bin/env bash
source /usr/local/bin/animaciones.sh 2>/dev/null || true

BAK_TGZ="/root/respaldo_total_vincel.tar.gz"
BAK_B64="/root/respaldo_total_base64.txt"
SERVICIOS=("bhttp-server.service" "udp-custom.service")
PKG_LIST="/root/udp/paquetes_apt.list"

preparar_dependencias() {
    mkdir -p /root/udp
    if command -v dpkg >/dev/null 2>&1; then
        dpkg --get-selections 2>/dev/null > "$PKG_LIST" || true
    fi
}

recolectar_rutas() {
    local -n out_ref="$1"
    local seen_file
    seen_file="$(mktemp)"

    add_path() {
        local p="$1"
        [ -z "$p" ] && return 0
        p="${p#\"}" ; p="${p%\"}"
        p="${p#\'}" ; p="${p%\'}"
        [ -e "$p" ] || return 0
        local real_p
        real_p="$(readlink -f "$p" 2>/dev/null || echo "$p")"
        for candidate in "$p" "$real_p"; do
            [ -e "$candidate" ] || continue
            local norm="${candidate#/}"
            if ! grep -qxF "$norm" "$seen_file" 2>/dev/null; then
                echo "$norm" >> "$seen_file"
                out_ref+=("$norm")
            fi
        done
    }

    add_libs_de_binario() {
        local bin="$1"
        [ -f "$bin" ] || return 0
        command -v ldd >/dev/null 2>&1 || return 0
        while IFS= read -r lib_p; do
            [ -n "$lib_p" ] && [ -e "$lib_p" ] && add_path "$lib_p"
        done < <(ldd "$bin" 2>/dev/null | awk '/=> \// {print $3} /^\// {print $1}')
    }

    preparar_dependencias

    for f in \
        /usr/local/bin/menu \
        /usr/local/bin/animaciones.sh \
        /usr/local/bin/rec16.sh \
        /usr/local/bin/recorder_recent.sh \
        /usr/local/bin/bloqueo_dispositivos.sh \
        /usr/local/bin/respaldo_panel.sh \
        /root/udp \
        /etc/iptables/rules.v4 \
        /etc/iptables/rules.v6 \
        /etc/ld.so.conf.d
    do
        add_path "$f"
    done

    for deb in /var/cache/apt/archives/*.deb; do
        [ -e "$deb" ] && add_path "$deb"
    done

    for svc in "${SERVICIOS[@]}"; do
        for dir_u in /etc/systemd/system /lib/systemd/system /usr/lib/systemd/system; do
            if [ -f "$dir_u/$svc" ]; then
                add_path "$dir_u/$svc"
                while IFS= read -r line; do
                    case "$line" in
                        ExecStart=*)
                            cmd="${line#ExecStart=}"
                            bin_path="$(echo "$cmd" | awk '{print $1}' | sed -E 's/^[-@+!]+//')"
                            if [[ "$bin_path" == /* ]]; then
                                add_path "$bin_path"
                                add_libs_de_binario "$bin_path"
                            else
                                resolved="$(command -v "$bin_path" 2>/dev/null || true)"
                                if [ -n "$resolved" ]; then
                                    add_path "$resolved"
                                    add_libs_de_binario "$resolved"
                                fi
                            fi
                            for tok in $cmd; do
                                tok_clean="${tok#\"}" ; tok_clean="${tok_clean%\"}"
                                if [[ "$tok_clean" == /* ]] && [ -e "$tok_clean" ]; then
                                    add_path "$tok_clean"
                                fi
                            done
                            ;;
                    esac
                done < "$dir_u/$svc"
            fi
        done
    done

    rm -f "$seen_file"
}

crear_respaldo() {
    if declare -f anim_spinner_rapido >/dev/null 2>&1; then
        anim_spinner_rapido "Empaquetando panel, servicios, binarios y dependencias..."
    fi

    mkdir -p /root/udp /usr/local/bin
    if [ -f /tmp/rec16.sh ] && [ ! -f /usr/local/bin/rec16.sh ]; then
        cp /tmp/rec16.sh /usr/local/bin/rec16.sh
        chmod +x /usr/local/bin/rec16.sh
    fi

    local archivos=()
    recolectar_rutas archivos

    if [ "${#archivos[@]}" -eq 0 ]; then
        echo "  No se encontraron archivos para respaldar."
        return 1
    fi

    tar -czhf "$BAK_TGZ" -C / "${archivos[@]}"
    base64 -w 0 "$BAK_TGZ" > "$BAK_B64" 2>/dev/null || base64 "$BAK_TGZ" | tr -d '\n' > "$BAK_B64"

    echo ""
    echo "  Respaldo TOTAL + DEPENDENCIAS creado correctamente:"
    echo "    - Archivo TAR.GZ : $BAK_TGZ ($(du -h "$BAK_TGZ" | awk '{print $1}'))"
    echo "    - Archivo BASE64 : $BAK_B64 ($(du -h "$BAK_B64" | awk '{print $1}'))"
    echo "    - Rutas incluidas: ${#archivos[@]}"
    echo ""
    read -r -p "Deseas ver ahora el bloque BASE64 en pantalla para copiarlo? [s/N]: " ver_b64
    if [[ "${ver_b64,,}" == "s" ]]; then
        echo "--- INICIO BASE64 ---"
        cat "$BAK_B64"
        echo ""
        echo "--- FIN BASE64 ---"
    fi
}

restaurar_respaldo() {
    local origen="${1:-$BAK_TGZ}"
    if [ ! -f "$origen" ]; then
        echo "  No existe el archivo de respaldo: $origen"
        return 1
    fi

    if declare -f anim_spinner_rapido >/dev/null 2>&1; then
        anim_spinner_rapido "Restaurando binarios, librerias, servicios y DBs..."
    fi

    tar -xzf "$origen" -C /

    chmod +x /usr/local/bin/menu \
             /usr/local/bin/animaciones.sh \
             /usr/local/bin/rec16.sh \
             /usr/local/bin/recorder_recent.sh \
             /usr/local/bin/bloqueo_dispositivos.sh \
             /usr/local/bin/respaldo_panel.sh 2>/dev/null || true

    if [ -f /usr/local/bin/menu ] && grep -q "/tmp/rec16.sh" /usr/local/bin/menu; then
        sed -i 's|/tmp/rec16.sh|/usr/local/bin/rec16.sh|g' /usr/local/bin/menu
    fi

    # Instalar .deb respaldados si existen y dpkg esta disponible
    if command -v dpkg >/dev/null 2>&1 && compgen -G "/var/cache/apt/archives/*.deb" >/dev/null 2>&1; then
        DEBIAN_FRONTEND=noninteractive dpkg -i --skip-same-version /var/cache/apt/archives/*.deb 2>/dev/null || true
    fi

    # Actualizar cache de librerias compartidas
    command -v ldconfig >/dev/null 2>&1 && ldconfig 2>/dev/null || true

    for svc in "${SERVICIOS[@]}"; do
        if [ -f "/etc/systemd/system/$svc" ]; then
            while IFS= read -r line; do
                case "$line" in
                    ExecStart=*)
                        bin_path="$(echo "${line#ExecStart=}" | awk '{print $1}' | sed -E 's/^[-@+!]+//')"
                        [ -f "$bin_path" ] && chmod +x "$bin_path" 2>/dev/null || true
                        ;;
                esac
            done < "/etc/systemd/system/$svc"
        fi
    done

    if command -v systemctl >/dev/null 2>&1; then
        systemctl daemon-reload 2>/dev/null || true
        for svc in "${SERVICIOS[@]}"; do
            if [ -f "/etc/systemd/system/$svc" ]; then
                systemctl enable "$svc" 2>/dev/null || true
                systemctl restart "$svc" 2>/dev/null || true
            fi
        done
    fi

    if [ -s /root/udp/bloqueados.db ]; then
        while IFS='|' read -r ip _; do
            ip="$(echo "$ip" | xargs)"
            if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
                for p in 8883 "${UDP_PORT:-7400}"; do
                    iptables -C INPUT -s "$ip" -p tcp --dport "$p" -j DROP 2>/dev/null || iptables -I INPUT 1 -s "$ip" -p tcp --dport "$p" -j DROP 2>/dev/null || true
                    iptables -C INPUT -s "$ip" -p udp --dport "$p" -j DROP 2>/dev/null || iptables -I INPUT 1 -s "$ip" -p udp --dport "$p" -j DROP 2>/dev/null || true
                done
            fi
        done < /root/udp/bloqueados.db
    fi

    if [ -x /usr/local/bin/recorder_recent.sh ]; then
        pkill -f recorder_recent.sh 2>/dev/null || true
        nohup /usr/local/bin/recorder_recent.sh >/dev/null 2>&1 &
    fi

    echo "  Restauracion TOTAL + DEPENDENCIAS completada."
    [ -f "$PKG_LIST" ] && echo "  Lista de paquetes guardada en: $PKG_LIST"
}

if [ "${1:-}" = "--restore" ]; then
    restaurar_respaldo "${2:-$BAK_TGZ}"
    exit $?
fi

if [ "${1:-}" = "--restore-b64" ]; then
    echo "Pega el texto BASE64 y presiona Enter, luego Ctrl+D:"
    tr -d '[:space:]' | base64 -d > "$BAK_TGZ"
    restaurar_respaldo "$BAK_TGZ"
    exit $?
fi

while true; do
    if declare -f anim_banner >/dev/null 2>&1; then
        anim_banner "RESPALDO TOTAL Y RESTAURACION"
    else
        printf "\n=== RESPALDO TOTAL Y RESTAURACION ===\n"
    fi
    echo "  [1] Crear respaldo TOTAL + dependencias (scripts, DBs, servicios, binarios, libs)"
    echo "  [2] Restaurar respaldo TOTAL desde $BAK_TGZ"
    echo "  [3] Restaurar pegando BASE64 (ideal para otro VPS)"
    echo "  [0] Volver al menu"
    read -r -p "Elige una opcion: " r_op

    case "$r_op" in
        1)
            crear_respaldo
            echo ""
            read -r -p "Presiona Enter para continuar..." _
            ;;
        2)
            restaurar_respaldo "$BAK_TGZ"
            echo ""
            read -r -p "Presiona Enter para continuar..." _
            ;;
        3)
            echo "Pega el BASE64 y luego presiona Enter y Ctrl+D:"
            tr -d '[:space:]' | base64 -d > "$BAK_TGZ" && restaurar_respaldo "$BAK_TGZ"
            echo ""
            read -r -p "Presiona Enter para continuar..." _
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