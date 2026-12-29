#!/usr/bin/env bash
# ops-gateway: porta de entrada restrita para o Open WebUI operar o homelab.
# Instalado como comando forcado (command=) na chave SSH do usuario openwebui-ops.
# Nao executa shell arbitrario: so verbos da lista abaixo, sem sudo.
# Verbos de escrita so existem se o arquivo /etc/ops-gateway/allow-write existir
# (no Agamemnon ele NAO deve existir: la e somente leitura).
set -u

ALLOW_WRITE_FILE="/etc/ops-gateway/allow-write"
COMPOSE_ROOTS=("/opt" "/srv" "$HOME")

# O comando chega em SSH_ORIGINAL_COMMAND, ex.: "logs jellyfin 200"
read -r -a ARGS <<< "${SSH_ORIGINAL_COMMAND:-}"
VERB="${ARGS[0]:-}"
ARG1="${ARGS[1]:-}"
ARG2="${ARGS[2]:-}"

valid_name() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$ ]]; }
valid_lines() { [[ "$1" =~ ^[0-9]{1,4}$ ]] && [ "$1" -le 1000 ]; }

case "$VERB" in
  # ---------- leitura (sempre permitida) ----------
  ps)
    docker ps -a --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}' 2>&1
    ;;
  logs)
    valid_name "$ARG1" || { echo "nome de container invalido"; exit 2; }
    LINES=200; valid_lines "$ARG2" && LINES="$ARG2"
    docker logs --tail "$LINES" --timestamps "$ARG1" 2>&1 | tail -c 20000
    ;;
  inspect)
    valid_name "$ARG1" || { echo "nome de container invalido"; exit 2; }
    docker inspect --format \
      'nome={{.Name}} estado={{.State.Status}} exit={{.State.ExitCode}} erro={{.State.Error}} restarts={{.RestartCount}} imagem={{.Config.Image}} portas={{json .NetworkSettings.Ports}} redes={{json .NetworkSettings.Networks}}' \
      "$ARG1" 2>&1
    ;;
  ports)
    ss -tulpn 2>/dev/null || ss -tuln
    ;;
  routes)
    ip route; echo ---; ip -brief address
    ;;
  disk)
    df -h -x tmpfs -x devtmpfs; echo ---; free -h; echo ---; uptime
    ;;
  health)
    systemctl --failed --no-pager 2>&1 | head -30
    ;;
  # ---------- escrita (so com allow-write) ----------
  restart)
    [ -f "$ALLOW_WRITE_FILE" ] || { echo "escrita nao permitida nesta maquina"; exit 3; }
    valid_name "$ARG1" || { echo "nome de container invalido"; exit 2; }
    docker restart "$ARG1" 2>&1
    ;;
  compose-up)
    [ -f "$ALLOW_WRITE_FILE" ] || { echo "escrita nao permitida nesta maquina"; exit 3; }
    DIR="$ARG1"
    ok=0
    for root in "${COMPOSE_ROOTS[@]}"; do
      case "$(realpath -m "$DIR")" in "$root"/*) ok=1 ;; esac
    done
    [ "$ok" = 1 ] || { echo "diretorio fora das raizes permitidas"; exit 2; }
    [ -f "$DIR/compose.yaml" ] || [ -f "$DIR/compose.yml" ] || [ -f "$DIR/docker-compose.yml" ] \
      || { echo "sem arquivo compose em $DIR"; exit 2; }
    (cd "$DIR" && docker compose up -d 2>&1 | tail -20)
    ;;
  *)
    echo "verbo nao permitido: $VERB"
    echo "leitura: ps logs inspect ports routes disk health"
    echo "escrita (se liberada): restart compose-up"
    exit 2
    ;;
esac
