"""
title: Homelab Ops (diagnostico e correcao com aprovacao)
author: Persefone para Jeferson
version: 0.1.0
description: Le estado/logs de containers no Agamemnon, Orfeu e Mac via SSH
  restrito (ops-gateway). Correcoes so executam com aprovacao explicita do
  usuario: o modelo propoe, o usuario responde APROVO, so entao aplica.
requirements: nenhuma (usa o ssh do sistema)
"""

import hashlib
import json
import os
import subprocess
import time

HOSTS = {
    "agamemnon": {"ip": "192.168.0.253", "write": False},
    "orfeu": {"ip": "192.168.0.10", "write": True},
    "mac": {"ip": "192.168.0.5", "write": True},
}
SSH_USER = "openwebui-ops"
SSH_KEY = os.environ.get("OPS_SSH_KEY", "/app/backend/data/ops_key")
PENDING_FILE = "/tmp/homelab_ops_pending.json"
APPROVAL_TTL = 600  # 10 minutos


def _ssh(host: str, command: str) -> str:
    info = HOSTS.get(host.lower())
    if not info:
        return f"host desconhecido: {host}. Use agamemnon, orfeu ou mac."
    try:
        result = subprocess.run(
            [
                "ssh", "-i", SSH_KEY,
                "-o", "StrictHostKeyChecking=accept-new",
                "-o", "ConnectTimeout=8",
                "-o", "BatchMode=yes",
                f"{SSH_USER}@{info['ip']}",
                command,
            ],
            capture_output=True, text=True, timeout=60,
        )
        out = (result.stdout or "") + (result.stderr or "")
        return out.strip()[:12000] or "(sem saida)"
    except Exception as exc:  # noqa: BLE001
        return f"erro de conexao com {host}: {exc}"


def _load_pending() -> dict:
    try:
        with open(PENDING_FILE) as fh:
            return json.load(fh)
    except Exception:  # noqa: BLE001
        return {}


def _save_pending(data: dict) -> None:
    with open(PENDING_FILE, "w") as fh:
        json.dump(data, fh)


class Tools:
    def __init__(self):
        self.citation = False

    # ---------------- leitura: livre ----------------
    def listar_containers(self, host: str) -> str:
        """Lista containers, estado e portas de uma maquina (agamemnon, orfeu ou mac)."""
        return _ssh(host, "ps")

    def ler_logs(self, host: str, container: str, linhas: int = 200) -> str:
        """Le as ultimas linhas de log de um container para diagnosticar falha."""
        return _ssh(host, f"logs {container} {int(linhas)}")

    def inspecionar_container(self, host: str, container: str) -> str:
        """Mostra estado, codigo de saida, restarts, portas e redes de um container."""
        return _ssh(host, f"inspect {container}")

    def ver_portas_e_rotas(self, host: str) -> str:
        """Mostra portas em escuta, rotas e enderecos da maquina (diagnostico de porta/rota)."""
        return _ssh(host, "ports") + "\n---\n" + _ssh(host, "routes")

    def ver_saude(self, host: str) -> str:
        """Mostra disco, memoria, uptime e servicos systemd falhos da maquina."""
        return _ssh(host, "disk") + "\n---\n" + _ssh(host, "health")

    # ---------------- escrita: proposta + aprovacao ----------------
    def propor_correcao(self, host: str, acao: str, alvo: str, motivo: str) -> str:
        """
        Propoe uma correcao SEM executar. acao: 'restart' (alvo=nome do
        container) ou 'compose-up' (alvo=diretorio do compose).
        Depois de propor, PARE e peca ao usuario para responder APROVO <codigo>.
        Nunca execute correcao sem essa aprovacao.
        """
        info = HOSTS.get(host.lower())
        if not info:
            return f"host desconhecido: {host}"
        if not info["write"]:
            return f"{host} e somente leitura. Proponha a correcao em texto para o usuario executar."
        if acao not in ("restart", "compose-up"):
            return "acao nao permitida. Use restart ou compose-up."
        code = hashlib.sha256(f"{host}|{acao}|{alvo}|{time.time()}".encode()).hexdigest()[:6]
        pending = _load_pending()
        pending[code] = {"host": host, "acao": acao, "alvo": alvo,
                         "motivo": motivo, "ts": time.time()}
        _save_pending(pending)
        return (
            f"PROPOSTA {code}: {acao} em {alvo} ({host}). Motivo: {motivo}. "
            f"Nada foi executado. Peca ao usuario para responder exatamente "
            f"'APROVO {code}' para executar, ou recusar."
        )

    def aplicar_correcao(self, codigo: str, aprovacao_do_usuario: str) -> str:
        """
        Executa a correcao proposta SOMENTE se aprovacao_do_usuario for
        exatamente o texto que o usuario digitou: 'APROVO <codigo>'.
        Nao invente a aprovacao; ela precisa vir da mensagem do usuario.
        """
        if aprovacao_do_usuario.strip().upper() != f"APROVO {codigo}".upper():
            return "aprovacao invalida. Nada executado."
        pending = _load_pending()
        item = pending.pop(codigo, None)
        _save_pending(pending)
        if not item:
            return "proposta nao encontrada ou ja usada. Nada executado."
        if time.time() - item["ts"] > APPROVAL_TTL:
            return "proposta expirada (10 min). Proponha de novo. Nada executado."
        result = _ssh(item["host"], f"{item['acao']} {item['alvo']}")
        return f"Executado: {item['acao']} {item['alvo']} em {item['host']}.\n{result}"
