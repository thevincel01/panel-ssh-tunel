#!/usr/bin/env bash
set -euo pipefail

# --- INICIO: VALIDACIÓN DE LICENCIA ---
API_URL="http://129.153.126.98:5000/verificar"
KEY_FILE="/etc/panel_ssh.key"

validar_licencia() {
  local user_key=""
  local server_ip=""
  local respuesta=""
  local status=""
  local mensaje=""
  local expira=""

  if [ -f "$KEY_FILE" ]; then
    user_key="$(tr -d '[:space:]' < "$KEY_FILE")"
  fi

  if [ -z "$user_key" ]; then
    clear
    echo "+=======================================================+"
    echo "|        ACTIVACIÓN DE LICENCIA - PANEL SSH / TUNEL     |"
    echo "+=======================================================+"
    read -rp "-> Ingresa tu KEY de licencia: " user_key
    user_key="$(echo "$user_key" | tr -d '[:space:]')"
  fi

  if [ -z "$user_key" ]; then
    echo "❌ Debes ingresar una KEY válida."
    exit 1
  fi

  server_ip="$(curl -fsSL --max-time 5 https://ifconfig.me 2>/dev/null || curl -fsSL --max-time 5 https://api.ipify.org 2>/dev/null || true)"
  server_ip="$(echo "$server_ip" | tr -d '[:space:]')"

  if [ -z "$server_ip" ]; then
    echo "❌ No se pudo obtener la IP pública de este servidor."
    exit 1
  fi

  respuesta="$(curl -fsS --max-time 10 -X POST "$API_URL" \
    -d "key=${user_key}" \
    -d "ip=${server_ip}" 2>/dev/null || true)"

  if [ -z "$respuesta" ]; then
    echo "❌ No se pudo conectar con el servidor de licencias ($API_URL)."
    exit 1
  fi

  status="$(printf '%s' "$respuesta" | grep -o '"status": *"[^"]*"' | head -n1 | cut -d'"' -f4)"
  mensaje="$(printf '%s' "$respuesta" | grep -o '"mensaje": *"[^"]*"' | head -n1 | cut -d'"' -f4)"
  expira="$(printf '%s' "$respuesta" | grep -o '"expira": *"[^"]*"' | head -n1 | cut -d'"' -f4)"

  if [ "$status" != "ok" ]; then
    rm -f "$KEY_FILE"
    echo "❌ Licencia rechazada: ${mensaje:-Acceso denegado}"
    exit 1
  fi

  printf '%s\n' "$user_key" > "$KEY_FILE"
  chmod 600 "$KEY_FILE"
  echo "✅ Licencia verificada correctamente (Vence: ${expira:-N/A})"
  sleep 1
}

validar_licencia
# --- FIN: VALIDACIÓN DE LICENCIA ---

REPO_BASE="https://raw.githubusercontent.com/thevincel01/panel-ssh-tunel/main"

# Nombres de archivos en tu repo (ajústalos si usas otros nombres)
SCRIPTS_LIST=(
  "menu"
  "respaldo_panel.sh"
  "animaciones.sh"
  "bloqueo_dispositivos.sh"
  "rec16.sh"
  "recorder_recent.sh"
)

ARCH_RAW="$(uname -m)"
case "$ARCH_RAW" in
  x86_64)
    ARCH_TAG="amd64"
    ;;
  aarch64|arm64)
    ARCH_TAG="arm64"
    ;;
  *)
    echo "Arquitectura no soportada automáticamente: $ARCH_RAW"
    exit 1
    ;;
esac

pausa() {
  echo ""
  read -rp "Presiona Enter para continuar..." _
}

descargar_archivo() {
  local url="$1"
  local destino="$2"
  local tmp_file
  tmp_file="$(mktemp)"

  if curl -fsSL -H "Cache-Control: no-cache" "$url" -o "$tmp_file" && [ -s "$tmp_file" ]; then
    mkdir -p "$(dirname "$destino")"
    mv "$tmp_file" "$destino"
    return 0
  else
    rm -f "$tmp_file"
    return 1
  fi
}

configurar_servicios_si_no_existen() {
  if [ ! -f /etc/systemd/system/udp-custom.service ]; then
    cat <<'EOF' > /etc/systemd/system/udp-custom.service
[Unit]
Description=UDP Custom Server (Port 7400)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
ExecStart=/root/udp/udp-custom -exclude 22,8883
Restart=always
RestartSec=3
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF
  fi

  if [ ! -f /etc/systemd/system/bhttp-server.service ]; then
    cat <<'EOF' > /etc/systemd/system/bhttp-server.service
[Unit]
Description=BHTTP Server
After=network-online.target ssh.service sshd.service
Wants=network-online.target
StartLimitIntervalSec=0

[Service]
Type=simple
User=root
ExecStart=/opt/bhttp/bhttp-server -listen 0.0.0.0 -port 8883
Restart=always
RestartSec=3
LimitNOFILE=1048576
AmbientCapabilities=CAP_NET_BIND_SERVICE
StandardOutput=journal
StandardError=journal
SyslogIdentifier=bhttp

[Install]
WantedBy=multi-user.target
EOF
  fi

  systemctl daemon-reload
}

instalar_completo() {
  echo ">>> Preparando directorios..."
  mkdir -p /usr/local/bin /root/udp /opt/bhttp /etc/bhttp /var/log/bhttp

  echo ">>> Descargando scripts del panel..."
  for script in "${SCRIPTS_LIST[@]}"; do
    echo "    - $script"
    if ! descargar_archivo "$REPO_BASE/$script" "/usr/local/bin/$script"; then
      echo "Error: no se pudo descargar '$script' desde $REPO_BASE/$script"
      return 1
    fi
    chmod +x "/usr/local/bin/$script"
  done

  configurar_servicios_si_no_existen

  echo ">>> Descargando binario udp-custom para arquitectura ($ARCH_TAG)..."
  if descargar_archivo "$REPO_BASE/bin/udp-custom-linux-$ARCH_TAG" "/root/udp/udp-custom"; then
    chmod +x /root/udp/udp-custom
    systemctl enable udp-custom.service 2>/dev/null || true
    systemctl restart udp-custom.service 2>/dev/null || true
  else
    echo "    Aviso: no se encontró bin/udp-custom-linux-$ARCH_TAG en el repositorio."
  fi

  echo ">>> Verificando binario bhttp-server para arquitectura ($ARCH_TAG)..."
  if descargar_archivo "$REPO_BASE/bin/bhttp-server-linux-$ARCH_TAG" "/opt/bhttp/bhttp-server"; then
    chmod +x /opt/bhttp/bhttp-server
    systemctl enable bhttp-server.service 2>/dev/null || true
    systemctl restart bhttp-server.service 2>/dev/null || true
  else
    echo "    Aviso: no se encontró bin/bhttp-server-linux-$ARCH_TAG en el repositorio."
    echo "    Si este servidor no usará BHTTP en $ARCH_TAG, puedes deshabilitar bhttp-server.service."
  fi

  echo ">>> Instalación completada. Ya puedes ejecutar 'menu'."
}

actualizar_scripts() {
  echo ">>> Actualizando scripts desde GitHub..."
  mkdir -p /usr/local/bin
  for script in "${SCRIPTS_LIST[@]}"; do
    echo "    - $script"
    if ! descargar_archivo "$REPO_BASE/$script" "/usr/local/bin/$script"; then
      echo "Error: no se pudo actualizar '$script'."
      return 1
    fi
    chmod +x "/usr/local/bin/$script"
  done
  echo ">>> Scripts actualizados correctamente."
}

restaurar_respaldo() {
  local ruta_tar
  read -rp "Ruta del archivo de respaldo (.tar.gz) [/root/respaldo_total_vincel.tar.gz]: " ruta_tar
  ruta_tar="${ruta_tar:-/root/respaldo_total_vincel.tar.gz}"

  if [ ! -f "$ruta_tar" ]; then
    echo "Error: no existe el archivo '$ruta_tar'."
    return 0
  fi

  echo ">>> Extrayendo respaldo desde $ruta_tar..."
  tar -xzf "$ruta_tar" -C /
  chmod +x /usr/local/bin/* 2>/dev/null || true
  chmod +x /root/udp/udp-custom 2>/dev/null || true
  chmod +x /opt/bhttp/bhttp-server 2>/dev/null || true
  systemctl daemon-reload
  echo ">>> Respaldo restaurado."
}

while true; do
  clear
  echo "+=======================================================+"
  echo "|        INSTALADOR PANEL SSH / TUNEL V2 (THE VINCEL)   |"
  echo "+=======================================================+"
  echo "  Arquitectura detectada: $ARCH_RAW ($ARCH_TAG)"
  echo "---------------------------------------------------------"
  echo "  [1] Instalar panel y binarios (según arquitectura)"
  echo "  [2] Actualizar solo scripts desde GitHub"
  echo "  [3] Restaurar respaldo (.tar.gz)"
  echo "  [4] Abrir panel principal (menu)"
  echo "  [0] Salir"
  echo "+=======================================================+"
  read -rp "-> Elige una opción: " OP

  case "$OP" in
    1) instalar_completo || true; pausa ;;
    2) actualizar_scripts || true; pausa ;;
    3) restaurar_respaldo; pausa ;;
    4) exec /usr/local/bin/menu ;;
    0) echo "Saliendo..."; exit 0 ;;
    *) echo "Opción no válida."; sleep 1 ;;
  esac
done
