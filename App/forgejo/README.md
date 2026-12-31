# Forgejo no Agamemnon — espelho + publicação [F1]

Forgejo privado no Agamemnon com três papéis, nesta ordem:

1. **Espelho pull** dos repositórios principais do GitHub (plano B de
   soberania: se o GitHub cair ou a conta travar, o código está em casa).
2. **Registro de imagens** próprio, para o Orfeu puxar sem depender do
   GHCR — começando por um app de prova.
3. **Runner isolado** que constrói e publica essas imagens.

O GitHub continua sendo a casa pública e o CI oficial. **Sem push
duplo**: você e a Perséfone seguem trabalhando no GitHub; o Forgejo só
puxa. O GHCR continua oficial até a prova no Orfeu passar.

## Desenho e segurança

- Cadastro fechado, só o seu usuário admin, nada visível sem login.
- Portas presas em `127.0.0.1`; quem expõe é o **Tailscale Serve** do
  host, com HTTPS e só para a sua rede. Nada no Traefik/cloudflared,
  **sem exposição pública**.
- Banco **SQLite** dentro do volume `/srv/stacks/forgejo/data`.
- Runner executa código de repo dentro de um **Docker-in-Docker
  privado** (`forgejo-dind`): sem socket do Docker do host, sem volume
  de dados, rede só da stack. Privileged existe só nesse container
  descartável — é o risco conhecido e contido do desenho.
- Nenhum segredo no Git: token do GitHub você cola direto no painel do
  Forgejo; registro do runner e `.env` ficam só no host.

## Passo 1 — subir a stack (Agamemnon)

Comandos curtos, nesta máquina:

```bash
sudo mkdir -p /srv/stacks/forgejo/data /srv/stacks/forgejo/runner-data /srv/stacks/forgejo/dind
sudo chown -R 1000:1000 /srv/stacks/forgejo/data
```

Crie `/srv/stacks/forgejo/.env` a partir do `.env.example` desta pasta,
com o nome do Agamemnon no seu Tailscale
(`FORGEJO_DOMAIN=agamemnon.<sua-tailnet>.ts.net`). Depois, na pasta
desta stack no checkout do GitOps:

```bash
docker compose up -d forgejo
tailscale serve --bg http://127.0.0.1:3000
```

Crie o seu usuário admin (a senha você digita aí, nunca no chat):

```bash
docker exec -it -u git forgejo forgejo admin user create --admin --username jeferson --email SEU-EMAIL --password 'SUA-SENHA'
```

Abra `https://agamemnon.<sua-tailnet>.ts.net` e entre. Se o nome
MagicDNS for outro, ajuste `FORGEJO_DOMAIN` e recrie o container.

## Passo 2 — espelhos pull (no painel do Forgejo)

Token no GitHub, criado por você: **Settings → Developer settings →
Fine-grained tokens**, só leitura (**Contents: Read-only**,
**Metadata: Read-only**), limitado aos repos abaixo. Esse token você
cola direto no formulário do Forgejo — nunca no chat, nunca no Git.

Para cada repo: **+ → New Migration → GitHub**, cole a URL e o token,
marque **“This repository will be a mirror”**, intervalo **8h**,
privado, e confirme. Sem push duplo: o espelho é só leitura aqui.

| Espelho | Origem no GitHub |
|---|---|
| VerticeLab | `verticelab/VerticeLab` |
| JEFPARK | `ao-jeferson/JEFPARK` |
| HadesTech | `ao-jeferson/HadesTech` |
| agamemnon-gitops | `ao-jeferson/agamemnon-gitops` |

Outros que fizerem sentido depois (ex.: `IA-Server`): mesmo caminho.
Para ver os espelhos: página inicial do Forgejo, cada repo mostra
“Mirror of …” e a última sincronização; **Settings → Mirror** força
sincronizar agora.

## Passo 3 — runner isolado (Agamemnon)

No painel: **Site Administration → Actions → Runners → Create new
runner** e copie o token de registro. No Agamemnon, cole ele direto no
comando (não vai para o chat nem para o Git):

```bash
docker compose run --rm forgejo-runner forgejo-runner register --no-interactive --instance https://agamemnon.<sua-tailnet>.ts.net --token COLE-AQUI --name agamemnon --labels ubuntu-latest:docker://ghcr.io/catthehacker/ubuntu:act-22.04,docker:docker://node:20-bookworm
docker compose up -d
```

O runner deve aparecer **online** em Site Administration → Actions →
Runners. Ele só enxerga o Forgejo e o dind privado.

## Passo 4 — prova de publicação (HadesTech)

O repo HadesTech ganhou `.forgejo/workflows/forgejo-release.yml`
(inofensivo no GitHub, que ignora a pasta `.forgejo`). Depois que o
espelho sincronizar, no Forgejo abra o repo HadesTech → **Actions →
forgejo-release → Run workflow**. Ele constrói a imagem do site e
publica no registro do Forgejo:

```text
agamemnon.<sua-tailnet>.ts.net/jeferson/hadestech-site:latest
agamemnon.<sua-tailnet>.ts.net/jeferson/hadestech-site:sha-<commit>
```

Confira em **Packages** no seu perfil. Publicar de verdade depois é
tag `v*` no GitHub → espelho puxa → workflow roda e versiona igual.

## Passo 5 — Orfeu puxando do Forgejo (prova, um app)

O agente do Orfeu já é genérico: a imagem vem do manifesto, com
health, rollback e recriando só o container do app. Trocar GHCR por
Forgejo é trocar o nome da imagem + um login só leitura.

No Forgejo: **Settings → Applications → Generate token** com escopo
`read:package`. No Orfeu (o agente roda como root, então login no
root — lição do GHCR):

```bash
sudo docker login agamemnon.<sua-tailnet>.ts.net -u jeferson
```

Cole o token quando pedir a senha. Depois, no manifesto do app de
prova, troque a imagem para
`agamemnon.<sua-tailnet>.ts.net/jeferson/hadestech-site` mantendo o
canal/tag, e force o agente:

```bash
sudo systemctl start orfeu-agent.service
```

Prova aprovada = container sobe, health responde e o status do agente
mostra a versão nova. **Voltar ao GHCR** é desfazer a troca da imagem
no manifesto e forçar o agente de novo — nada mais muda. Até essa
prova passar, o GHCR segue oficial para todo o resto.

Pré-requisito honesto: o Orfeu precisa alcançar o Agamemnon pelo
Tailscale (mesma tailnet, MagicDNS resolvendo). Se o nome não
resolver no Orfeu, pare aqui e a gente resolve a rede antes.

## Backup

`backup-forgejo.sh` nesta pasta: dump oficial + pacotes, com cópia
**fora do Agamemnon** e retenção de 14 dias. Agende no cron do
Agamemnon apontando para um destino externo que você já tenha
(disco do Érebo, NAS, rclone):

```bash
# crontab -e  (03:30 todo dia)
30 3 * * * FORGEJO_BACKUP_DEST=/mnt/backup-fora/forgejo /srv/stacks/forgejo/backup-forgejo.sh >> /var/log/forgejo-backup.log 2>&1
```

Restaurar é o caminho inverso: volume novo, `forgejo dump` importado
com a mesma versão, pacotes descompactados em `data/gitea/packages`.
Teste de restauração vale mais que backup bonito: fazer uma vez.

## Riscos honestos

- O dind privileged é o ponto fraco contido: código malicioso num
  workflow tentaria escapar dele. Mitigação: runner só roda workflow
  dos seus repos espelhados, sem segredo além do token do próprio job,
  e o Agamemnon não é exposto. Não rode workflow de repo de terceiro.
- SQLite é ótimo para um usuário; se um dia virar multiusuário pesado,
  migra para Postgres com calma.
- Espelho pull não traz issues/PRs do GitHub, só o Git (código,
  branches, tags). É plano B de código, não clone do GitHub inteiro.
- Se o Agamemnon cair, registro e espelho caem juntos — por isso o
  backup fora dele e o GHCR oficial até a prova passar.
