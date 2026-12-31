#!/usr/bin/env bash
# Backup do Forgejo do Agamemnon: dump oficial (repos, banco SQLite,
# config) + pacotes/imagens do registro, com cópia FORA do Agamemnon.
#
# Uso no Agamemnon (cron diário, ver README):
#   FORGEJO_BACKUP_DEST=/mnt/backup-fora/forgejo ./backup-forgejo.sh
#
# FORGEJO_BACKUP_DEST deve ser um destino fora desta máquina: disco do
# Érebo montado, NAS, rclone, o que já existir na rotina. Sem destino
# externo o script falha de propósito — backup só local não é backup.
set -euo pipefail

DEST="${FORGEJO_BACKUP_DEST:-}"
DATA_DIR="${FORGEJO_DATA_DIR:-/srv/stacks/forgejo/data}"
KEEP_DAYS="${FORGEJO_BACKUP_KEEP_DAYS:-14}"
STAMP="$(date +%Y%m%d-%H%M%S)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -z "$DEST" ]; then
  echo "ERRO: defina FORGEJO_BACKUP_DEST com um destino fora do Agamemnon." >&2
  exit 1
fi
mkdir -p "$DEST"

# 1) Dump oficial de dentro do container (consistente com o SQLite).
docker exec -u git forgejo forgejo dump \
  --config /data/gitea/conf/app.ini \
  --file "/data/forgejo-dump-${STAMP}.zip" >/dev/null
mv "${DATA_DIR}/forgejo-dump-${STAMP}.zip" "${WORK}/"

# 2) Registro de pacotes/imagens (o dump não garante essa parte).
if [ -d "${DATA_DIR}/gitea/packages" ]; then
  tar -czf "${WORK}/forgejo-packages-${STAMP}.tar.gz" \
    -C "${DATA_DIR}/gitea" packages
fi

# 3) Checksums + cópia para fora + retenção.
(cd "$WORK" && sha256sum ./* > "forgejo-backup-${STAMP}.sha256")
cp -a "${WORK}/." "${DEST}/"
find "$DEST" -maxdepth 1 -name 'forgejo-*' -mtime "+${KEEP_DAYS}" -delete

echo "Backup ${STAMP} copiado para ${DEST} (retenção ${KEEP_DAYS} dias)."
ls -lh "$DEST" | tail -5
