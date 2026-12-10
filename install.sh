#!/usr/bin/env bash
set -euo pipefail

# Cambia thevincel01 y panel-ssh-tunel por los datos reales de tu repositorio en GitHub
REPO_BASE="https://raw.githubusercontent.com/thevincel01/panel-ssh-tunel/main"

# Nombres de archivos en tu repo (ajústalos si usas otros nombres)
SCRIPTS_LIST=(
  "menu"
  "respaldo_panel.sh"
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
  curl -fsSL -H "Cache-Control: no-cache" "$url" -o "$destino"
}

configurar_servicios_si_no_existen() {
  if [ ! -f /etc/systemd/system/udp-custom.service ] && [ -x /root/udp/udp-custom ]; then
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

  if [ ! -f /etc/systemd/system/bhttp-server.service ] && [ -x /opt/bhttp/bhttp-server ]; then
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
    descargar_archivo "$REPO_BASE/$script" "/usr/local/bin/$script"
    chmod +x "/usr/local/bin/$script"
  done

  echo ">>> Descargando binario udp-custom para arquitectura ($ARCH_TAG)..."
  if descargar_archivo "$REPO_BASE/bin/udp-custom-linux-$ARCH_TAG" "/root/udp/udp-custom"; then
    chmod +x /root/udp/udp-custom
    systemctl enable udp-custom.service 2>/dev/null || true
  else
    echo "    Aviso: no se encontró bin/udp-custom-linux-$ARCH_TAG en el repositorio."
  fi

  echo ">>> Verificando binario bhttp-server para arquitectura ($ARCH_TAG)..."
  if descargar_archivo "$REPO_BASE/bin/bhttp-server-linux-$ARCH_TAG" "/opt/bhttp/bhttp-server"; then
    chmod +x /opt/bhttp/bhttp-server
    systemctl enable bhttp-server.service 2>/dev/null || true
  else
    echo "    Aviso: no se encontró bin/bhttp-server-linux-$ARCH_TAG en el repositorio."
    echo "    Si este servidor no usará BHTTP en $ARCH_TAG, puedes deshabilitar bhttp-server.service."
  fi

  configurar_servicios_si_no_existen

  echo ">>> Instalacion completada. Ya puedes ejecutar 'menu'."
}

actualizar_scripts() {
  echo ">>> Actualizando scripts desde GitHub..."
  mkdir -p /usr/local/bin
  for script in "${SCRIPTS_LIST[@]}"; do
    echo "    - $script"
    descargar_archivo "$REPO_BASE/$script" "/usr/local/bin/$script"
    chmod +x "/usr/local/bin/$script"
  done
  echo ">>> Scripts actualizados correctamente."
}

restaurar_respaldo() {
  read -rp "Ruta del archivo de respaldo (.tar.gz) [/root/respaldo_total_vincel.tar.gz]: " RUTA_TAR
  RUTA_TAR="${RUTA_TAR:-/root/respaldo_total_vincel.tar.gz}"

  if [ ! -f "$RUTA_TAR" ]; then
    echo "Error: no existe el archivo '$RUTA_TAR'."
    return 1
  fi

  echo ">>> Extrayendo respaldo desde $RUTA_TAR..."
  tar -xzf "$RUTA_TAR" -C /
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
  echo "  [1] Instalar panel y binarios (segun arquitectura)"
  echo "  [2] Actualizar solo scripts desde GitHub"
  echo "  [3] Restaurar respaldo (.tar.gz)"
  echo "  [4] Abrir panel principal (menu)"
  echo "  [0] Salir"
  echo "+=======================================================+"
  read -rp "-> Elige una opcion: " OP

  case "$OP" in
    1) instalar_completo; pausa ;;
    2) actualizar_scripts; pausa ;;
    3) restaurar_respaldo; pausa ;;
    4) exec /usr/local/bin/menu ;;
    0) echo "Saliendo..."; exit 0 ;;
    *) echo "Opcion no valida."; sleep 1 ;;
  esac
done
