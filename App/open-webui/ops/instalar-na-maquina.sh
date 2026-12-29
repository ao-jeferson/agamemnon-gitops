#!/usr/bin/env bash
# Rodar UMA VEZ em cada maquina (Agamemnon, Orfeu, Mac adaptado).
# Uso: sudo bash instalar-na-maquina.sh <chave-publica> [escrita]
#   escrita = libera restart/compose-up (Orfeu e Mac). Sem isso: so leitura (Agamemnon).
set -euo pipefail

PUBKEY="${1:?passe a chave publica entre aspas}"
MODE="${2:-leitura}"

id openwebui-ops >/dev/null 2>&1 || useradd -m -s /bin/bash openwebui-ops
# docker sem sudo para leitura de containers/logs
usermod -aG docker openwebui-ops || true

install -m 755 ops-gateway.sh /usr/local/bin/ops-gateway
mkdir -p /etc/ops-gateway
if [ "$MODE" = "escrita" ]; then
  touch /etc/ops-gateway/allow-write
  echo "escrita LIBERADA nesta maquina (restart/compose-up com aprovacao)"
else
  rm -f /etc/ops-gateway/allow-write
  echo "somente leitura nesta maquina"
fi

HOME_OPS="$(getent passwd openwebui-ops | cut -d: -f6)"
mkdir -p "$HOME_OPS/.ssh"
# command= forca o gateway: a chave nao abre shell, so os verbos da lista
echo "command=\"/usr/local/bin/ops-gateway\",no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty $PUBKEY" \
  > "$HOME_OPS/.ssh/authorized_keys"
chown -R openwebui-ops:openwebui-ops "$HOME_OPS/.ssh"
chmod 700 "$HOME_OPS/.ssh"; chmod 600 "$HOME_OPS/.ssh/authorized_keys"
echo "pronto. Teste: ssh -i ops_key openwebui-ops@<ip> ps"
