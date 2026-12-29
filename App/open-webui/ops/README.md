# Homelab Ops no Open WebUI

Modelo diagnostica sozinho (logs, portas, rotas, estado) e so corrige
(restart, compose-up) depois que o usuario responde `APROVO <codigo>`.
Agamemnon (192.168.0.253) somente leitura. Orfeu (.10) e Mac (.5) com escrita aprovada.

## Arquivos
- `ops-gateway.sh` — instalado em cada maquina; lista fechada de verbos, sem shell, sem sudo.
- `instalar-na-maquina.sh` — cria usuario `openwebui-ops`, chave forcada no gateway.
- `homelab_ops_tool.py` — ferramenta para importar em Open WebUI > Workspace > Ferramentas.

## Instalacao
1. No Agamemnon, gerar a chave (nunca versionar a privada):
   `ssh-keygen -t ed25519 -f /srv/stacks/open-webui/ops/ops_key -N ""`
2. Copiar esta pasta `ops/` para cada maquina e rodar:
   - Agamemnon: `sudo bash instalar-na-maquina.sh "<conteudo de ops_key.pub>"`
   - Orfeu:     `sudo bash instalar-na-maquina.sh "<conteudo de ops_key.pub>" escrita`
   - Mac: criar usuario openwebui-ops, ativar Acesso Remoto (SSH), mesma chave forcada.
3. Recriar o Open WebUI pelo GitOps (merge na main sincroniza e recria o container).
4. No Open WebUI: Workspace > Ferramentas > importar `homelab_ops_tool.py`,
   ativar no modelo gpt-oss:20b.
5. Testar: "lista os containers do orfeu" e depois uma correcao esperando o APROVO.

## Seguranca
- A chave nao abre shell: `command=` forca o gateway, verbos fechados, sem sudo.
- Escrita so onde houver `/etc/ops-gateway/allow-write` (nunca no Agamemnon).
- Correcao exige `APROVO <codigo>` em ate 10 minutos; codigo de uso unico.
- Revogar: apagar a linha da chave em `~openwebui-ops/.ssh/authorized_keys`.
- Nunca liberar: apagar volume/dado, rede do Agamemnon, porta para internet, credencial.
