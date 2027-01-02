#!/usr/bin/env bash
# ollama-bajo-demanda.sh: activa Ollama solo al primer uso (0 MiB en reposo) con límites
# de memoria por consumo y autoapagado tras inactividad mediante systemd-socket-proxyd.
#
#   ~/dotfiles/instalar/ollama-bajo-demanda.sh            aplica la configuración bajo demanda
#   ~/dotfiles/instalar/ollama-bajo-demanda.sh --simular  muestra cada cambio sin tocar nada
#   ~/dotfiles/instalar/ollama-bajo-demanda.sh --deshacer vuelve a ollama.service siempre activo
set -uo pipefail

SIMULAR=0
DESHACER=0
for arg in "$@"; do
    case "$arg" in
        --simular)  SIMULAR=1 ;;
        --deshacer) DESHACER=1 ;;
        -h|--help)
            sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) echo "Opción desconocida: $arg (usa --simular o --deshacer)" >&2; exit 2 ;;
    esac
done

B=$'\e[1m'; NAR=$'\e[38;2;245;158;45m'; VER=$'\e[38;2;169;207;84m'; AMA=$'\e[38;2;236;197;79m'; ROJ=$'\e[38;2;255;85;92m'; R=$'\e[0m'
paso() { printf '\n%s==> %s%s\n' "$NAR$B" "$*" "$R"; }
ok()   { printf '%s  ✓ %s%s\n' "$VER" "$*" "$R"; }
err()  { printf '%s  ✗ %s%s\n' "$ROJ" "$*" "$R"; }
run()  { if [ "$SIMULAR" = 1 ]; then printf '  %s[simular]%s %s\n' "$B" "$R" "$*"; return 0; fi; "$@"; }

escribir() {  # escribir RUTA [MODO] (contenido por stdin)
    local dst=$1 modo=${2:-644} tmp
    tmp=$(mktemp); cat > "$tmp"
    if cmp -s "$tmp" "$dst" 2>/dev/null; then ok "$dst ya estaba bien"; rm -f "$tmp"; return 0; fi
    if [ "$SIMULAR" = 1 ]; then
        printf '  %s[simular]%s escribir %s (modo %s):\n' "$B" "$R" "$dst" "$modo"
        sed 's/^/      /' "$tmp"; rm -f "$tmp"; return 0
    fi
    sudo install -Dm"$modo" "$tmp" "$dst" && rm -f "$tmp" && ok "escrito $dst"
}

[ "$EUID" -ne 0 ] || { err "Ejecútalo SIN sudo (lo pedirá cuando haga falta)."; exit 1; }
if [ "$DESHACER" = 0 ] && [ ! -x /usr/lib/systemd/systemd-socket-proxyd ]; then
    err "No se encontró /usr/lib/systemd/systemd-socket-proxyd."
    exit 1
fi
[ "$SIMULAR" = 1 ] || sudo -v || exit 1

DROPIN_DIR="/etc/systemd/system/ollama.service.d"
PROXY_SOCKET="/etc/systemd/system/ollama-proxy.socket"
PROXY_SERVICE="/etc/systemd/system/ollama-proxy.service"

if [ "$DESHACER" = 1 ]; then
    paso "Revirtiendo Ollama a servicio clásico siempre activo"
    run sudo systemctl disable --now ollama-proxy.socket ollama-proxy.service 2>/dev/null || true
    run sudo rm -f "$PROXY_SOCKET" "$PROXY_SERVICE"
    escribir "$DROPIN_DIR/orion-memoria.conf" <<'EOF'
# Mantiene ollama bajo demanda: descarga el modelo de RAM tras 5 min de inactividad.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Service]
Environment="OLLAMA_KEEP_ALIVE=5m"
Environment="OLLAMA_FLASH_ATTENTION=1"
EOF
    run sudo systemctl daemon-reload
    run sudo systemctl enable --now ollama.service
    ok "ollama.service restaurado al modo clásico"
    exit 0
fi

paso "Configurando Ollama bajo demanda real (0 MiB en reposo + límites cgroup)"

escribir "$DROPIN_DIR/sin-esperar-red.conf" <<'EOF'
# Ollama escucha en localhost: no necesita retrasar el arranque esperando red.
# Gestionado desde ~/dotfiles/instalar/ollama-bajo-demanda.sh
[Unit]
Wants=
After=local-fs.target
EOF

escribir "$DROPIN_DIR/orion-memoria.conf" <<'EOF'
# Ollama bajo demanda real (0 MiB en reposo) con límites de memoria por consumo (ORION).
# Gestionado desde ~/dotfiles/instalar/ollama-bajo-demanda.sh
[Unit]
StopWhenUnneeded=yes

[Service]
Environment="OLLAMA_HOST=127.0.0.1:11435"
Environment="OLLAMA_KEEP_ALIVE=3m"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
Environment="OLLAMA_NUM_PARALLEL=1"
Environment="OLLAMA_FLASH_ATTENTION=1"
ExecStartPost=/usr/bin/bash -c 'for i in $(seq 1 60); do (exec 3<>/dev/tcp/127.0.0.1/11435) 2>/dev/null && exit 0; sleep 0.1; done; exit 1'
MemoryHigh=4500M
MemoryMax=6G
CPUWeight=50
EOF

escribir "$PROXY_SOCKET" <<'EOF'
# Activación bajo demanda para Ollama en 127.0.0.1:11434 (0 MiB en reposo).
# Gestionado desde ~/dotfiles/instalar/ollama-bajo-demanda.sh
[Unit]
Description=Socket bajo demanda para Ollama (127.0.0.1:11434)

[Socket]
ListenStream=127.0.0.1:11434
NoDelay=true

[Install]
WantedBy=sockets.target
EOF

escribir "$PROXY_SERVICE" <<'EOF'
# Proxy de socket para despertar ollama.service al primer uso y apagarlo tras 5 min inactivo.
# Gestionado desde ~/dotfiles/instalar/ollama-bajo-demanda.sh
[Unit]
Description=Proxy bajo demanda para Ollama (autoapagado tras 5 min sin uso)
Requires=ollama.service
After=ollama.service
Requires=ollama-proxy.socket
After=ollama-proxy.socket
BindsTo=ollama.service

[Service]
Type=notify
ExecStart=/usr/lib/systemd/systemd-socket-proxyd --exit-idle-time=5min 127.0.0.1:11435
PrivateTmp=yes
EOF

run sudo systemctl daemon-reload
run sudo systemctl disable --now ollama.service
run sudo systemctl enable --now ollama-proxy.socket

ok "Ollama bajo demanda configurado (despierta en 127.0.0.1:11434, se apaga tras 5 min sin uso)"
if [ "$SIMULAR" = 1 ]; then
    printf '%s  ! Simulación completada. Para aplicar: ~/dotfiles/instalar/ollama-bajo-demanda.sh%s\n' "$AMA" "$R"
else
    printf '  Comprueba con: ollama list && systemctl status ollama-proxy.socket ollama.service --no-pager\n'
fi
