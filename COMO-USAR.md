# Como Usar o Sysnux — Guia Prático

**Script:** `sysnux.sh`  
**Público-alvo:** Técnicos de informática  
**Sistema:** Ubuntu 24.04 LTS ou superior e derivados compatíveis  
**Versão:** 1.1.3

---

## 1. Primeiros passos

```bash
chmod +x sysnux.sh
sudo ./sysnux.sh
```

- O Sysnux **exige root** (`sudo`).
- Verifica compatibilidade do sistema (Ubuntu/derivados).
- Cria/usa o log privado: `/var/log/sysnux.log`.
- Relatórios e backups gerados pelo menu são salvos no diretório atual (ou em `$MANUTENCAO_REPORT_DIR`).

> Execute a partir de uma pasta adequada (onde os relatórios/backups possam ser gravados).

---

## 2. Navegação

Menu principal (16 opções):

1. Atualização do sistema
2. Limpeza do sistema
3. Correção de pacotes quebrados
4. Diagnóstico de rede
5. Diagnóstico de disco e armazenamento
6. Diagnóstico de memória, CPU e processos
7. Logs e erros do sistema
8. Serviços e inicialização
9. Segurança básica
10. Relatório completo do sistema
11. Ferramentas extras para técnico
12. Otimização e performance
13. Instalação de aplicativos
14. Configurações de sistema
15. Hardware específico
16. Sair

- Digite o número e pressione **Enter**.
- `0` volta ao menu anterior.
- **Ctrl-D (EOF)** encerra o menu atual (não fica em loop).
- O modo `--cron-mode` foi desativado por segurança (se passado, o script sai com erro).

---

## 3. Guia rápido por objetivo

| Objetivo | Onde ir |
|---|---|
| Atualizar o sistema (rotina) | 1 → 1,2 (ou 9 para sequência; não inclui full-upgrade) |
| Limpar espaço | 2 → 9 (todas) ou 1/2/5/8 conforme o caso |
| Corrigir pacotes quebrados | 3 → 9 (sequencial) |
| Ver lock apt/dpkg | 3 → 7 (apenas diagnóstico; **não remove lock**) |
| Diagnóstico de rede | 4 → 8 (auto) / 4 (ping) / 10 (Wi-Fi) |
| Saúde do disco/SMART | 5 → 7 (SMART) / 1 / 5 / 9 |
| Ver o que deixa o PC lento | 6 → 4,5,8,12 |
| Ver erros do sistema | 7 → 1 (erros boot) / 6 (serviços falhos) / 8 (buscar) |
| Ver/ajustar serviços | 8 → 1,4,5,7,8 |
| Segurança básica | 9 → 1,2 (UFW), 3 (portas), 7 (updates de segurança), 8/11 |
| Relatório completo | 10 |
| Instalar ferramentas de técnico | 11 → 1 |
| Simular sem alterar (dry-run) | 11 → 9 |
| Otimizar performance | 12 (leia avisos; faça backup/snapshot) |
| Instalar aplicativos | 13 |
| Ajustes de sistema (locale/GNOME/DNS/UFW baseline) | 14 |
| Ajustes de hardware (Ryzen/AMD/sensors) | 15 (com gates/confirmações) |

---

## 4. O que cada módulo faz (resumo)

### 1) Atualização
`apt update/upgrade/full-upgrade` (full-upgrade pede confirmação), lista upgradable, atualiza Snap/Flatpak/firmware (quando disponíveis), verifica necessidade de reboot. A opção “todas” executa sequência segura (sem full-upgrade).

### 2) Limpeza
Simula autoremove e pede confirmação antes de remover; limpa cache APT; thumbnails do usuário; temporários via `systemd-tmpfiles --clean`; journalctl (7/14 dias ou tamanho); mostra espaço; maiores dirs em `/var`; limpa snaps antigas.

### 3) Correção de pacotes
`dpkg --configure -a`, `--fix-broken`, `apt-get check`, `--fix-missing`, hold/unhold, diagnóstico de locks (sem remover), backup do `/var/lib/dpkg/status` (somente diagnóstico, sem restauração), correção sequencial.

### 4) Rede
Interfaces/rotas/DNS, ping (gateway/1.1.1.1/8.8.8.8), resolução DNS, status NM/netplan, reinício de serviços de rede (com confirmação), diagnóstico automático, validação/geração netplan sem aplicar, Wi-Fi, SSH, teste de velocidade.

### 5) Disco
Espaço, lsblk/blkid/mount/inodes, maiores diretórios, SMART (diagnóstico), TRIM/`fstrim`, erros de disco no journal, USB/PCI/DMI, temperatura.

### 6) CPU/Memória
RAM/swap/uptime/lscpu, top processos por memória/CPU, swap+vmstat, zumbis, alerta de carga, htop, matar processo por **nome exato** (com bloqueio de processos essenciais e confirmação dupla), bateria, I/O wait.

### 7) Logs
Erros/avisos do boot, dmesg, logs apt/auth, serviços falhos, exportação `.tar.gz` (pode conter dados sensíveis), busca por palavra-chave.

### 8) Serviços
Listar falhos/ativos/habilitados, status/restart, habilitar/desabilitar (serviços críticos protegidos; desativação exige confirmação textual), `systemd-analyze`/blame.

### 9) Segurança
UFW status/ativar (com cuidado em SSH), portas abertas, usuários com shell, últimos logins/falhas, listar atualizações de segurança (não instala), permissões de arquivos críticos, AppArmor, integridade de pacotes.

### 10) Relatório
Gera `relatorio-sysnux-<HOST>-<DATA>-<SUFIXO>.txt` (privado) com resumo do sistema e recomendações. Revise antes de compartilhar.

### 11) Ferramentas extras
Instala pacotes úteis, abre ncdu/htop, mostra hardware (`lshw`/`inxi`), backup de seleções dpkg e `/etc/apt`, neofetch/fastfetch, **dry-run** (opção 9), info Docker.

### 12) Otimização e performance (alto impacto)
Sysctl de performance (BBR/buffers/swappiness), Wi-Fi powersave, ZRAM+earlyoom, desativar zswap no GRUB (exige update-grub/reboot), habilitar `fstrim.timer`, habilitar pacotes amd64v3 (confirmação `EU ENTENDO` + checagem de CPU), instalar comando `sysup`.

### 13) Instalação de aplicativos
Chrome, FDM, LinuxToys, VirtualBox (+ Extension Pack), categorias Flatpak (escritório/dev/utilitários/internet/jogos), ferramentas dev, CLI modernas, codecs, Mesa/Vulkan, PPA Kisak Mesa (confirmação `EU ENTENDO`), monitoramento, Nala, Oh My Posh.

### 14) Configurações de sistema
Locale pt_BR + fuso `America/Sao_Paulo`, ajustes GNOME/Mutter, ferramentas de extensões, tema Conflux, DNS Cloudflare no systemd-resolved (com confirmação/rollback), restaurar DNS padrão, regra LocalSend (porta 53317) para sub-rede LAN, baseline de segurança (UFW + unattended-upgrades).

### 15) Hardware específico
Perfil Tuned para Ryzen 5 3500U (somente se CPU detectada), `amdgpu ppfeaturemask=0xffffffff` (somente com GPU AMD; atualiza initramfs), adicionar usuário a `video`/`render`, instalar radeontop/lm-sensors e `sensors-detect`.

---

## 5. Modo simulação (dry-run)

- Ative/desative em **11 → 9**.
- No modo simulação, o Sysnux não aplica alterações de sistema nem cria relatórios/backups/arquivos de saída; mostra o que faria.
- Mensagens de sucesso aparecem com prefixo `[DRY-RUN]`.
- Algumas consultas de leitura podem executar normalmente (o script registra o modo).

Use dry-run antes de módulos 12–15.

---

## 6. Segurança e cuidados

- **Não remova locks do apt/dpkg manualmente.** Use o módulo 3 → 7 para diagnosticar e aguarde o processo.
- **Não restaure `/var/lib/dpkg/status`** diretamente a partir do backup; o backup é para diagnóstico.
- **SSH + UFW:** cuidado ao ativar firewall remotamente; o Sysnux tenta bloquear ativação em SSH detectada quando o UFW está inativo.
- **Ações de alto impacto:** full-upgrade, GRUB/zswap, amd64v3, PPA Kisak, DNS Cloudflare, baseline UFW, ppfeaturemask, alterações em `/etc` — revise e tenha snapshot/backup.
- **Relatórios/logs exportados podem conter dados sensíveis** (hostname, usuários, rede, portas). Revise antes de compartilhar.

---

## 7. Logs e solução de problemas

Log: `/var/log/sysnux.log` (privado)

```bash
sudo tail -50 /var/log/sysnux.log
sudo grep "ERRO" /var/log/sysnux.log
sudo tail -f /var/log/sysnux.log
```

| Problema | Ação sugerida |
|---|---|
| "Permissão negada" | Execute com `sudo ./sysnux.sh` |
| Lock do apt/dpkg | Módulo 3 → 7, aguarde (não remova lock) |
| Comando não encontrado | Módulo 11 → 1 (instalar ferramentas) |
| Sem internet | Módulo 4 → 8 (diagnóstico) |
| SMART indisponível | Instalar `smartmontools` (Módulo 11 → 1) |
| `--cron-mode` recusado | Comportamento esperado (modo automático desativado) |

---

## 8. Arquivos gerados

| Arquivo | Local |
|---|---|
| Log | `/var/log/sysnux.log` |
| Relatório | `./relatorio-sysnux-<HOST>-<DATA>-<SUFIXO>.txt` (ou `$MANUTENCAO_REPORT_DIR`) |
| Exportação de logs | `./logs-sistema-<HOST>-<DATA>-<SUFIXO>.tar.gz` |
| Backup lista de pacotes | `./pacotes-instalados-<HOST>-<DATA>-<SUFIXO>.txt` |
| Backup repositórios | `./repositorios-backup-<HOST>-<DATA>-<SUFIXO>.tar.gz` |
| Backup status dpkg | `/var/backups/dpkg-status-backup-<DATA>-<SUFIXO>.txt` |
| Backups de configs | `/var/backups/sysnux/<DATA>-<PID>-<RANDOM>/` |
| Comando sysup | `/usr/local/bin/sysup` (se instalado) |

Todos os relatórios/backups são criados com permissões privadas.
