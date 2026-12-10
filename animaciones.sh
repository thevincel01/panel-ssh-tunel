#!/usr/bin/env bash

anim_spinner() {
    local msg="${1:-Procesando...}"
    local pid="$2"
    local frames=('|' '/' '-' '\')
    local i=0
    while kill -0 "$pid" 2>/dev/null; do
        printf "\r\033[1;36m[%s]\033[0m \033[1;37m%s\033[0m" "${frames[$((i % ${#frames[@]}))]}" "$msg"
        i=$((i + 1))
        sleep 0.12
    done
    printf "\r\033[K"
}

anim_carga_menu() {
    local i
    printf "\033[1;36mCargando panel: \033[0m["
    for i in 1 2 3 4 5 6 7 8 9 10; do
        printf "\033[1;32m#\033[0m"
        sleep 0.04
    done
    printf "] \033[1;32mOK\033[0m\n"
    sleep 0.15
}

anim_banner() {
    local titulo="${1:-PANEL}"
    printf "\033[1;35m================================================\n"
    printf "  >>> %s <<<\n" "$titulo"
    printf "================================================\033[0m\n"
}

anim_spinner_rapido() {
    local msg="${1:-Ejecutando opcion...}"
    local frames=('|' '/' '-' '\')
    local i
    for i in 0 1 2 3 4 5; do
        printf "\r\033[1;36m[%s]\033[0m \033[1;37m%s\033[0m" "${frames[$((i % 4))]}" "$msg"
        sleep 0.06
    done
    printf "\r\033[K"
}