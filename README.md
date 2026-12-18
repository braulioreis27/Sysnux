# Sysnux

**Versão:** 1.1.3 · **Compatibilidade:** Ubuntu 24.04 LTS ou superior e derivados compatíveis · **Licença:** MIT

---

## Sobre

**Sysnux** é um script em Bash para manutenção e diagnóstico de sistemas Ubuntu. Possui menu interativo com **15 módulos** e geração privada de relatórios.

Criado para técnicos de informática que precisam de uma ferramenta unificada para diagnóstico, limpeza, atualização e segurança de estações Ubuntu.

## Conteúdo

- [Funcionalidades](#funcionalidades)
- [Instalação](#instalação)
- [Uso](#uso)
- [Segurança](#segurança)
- [Estrutura do projeto](#estrutura-do-projeto)
- [Changelog](#changelog)
- [Licença](#licença)

---

## Funcionalidades

| Módulo | Descrição | Destaques |
|--------|-----------|-----------|
| 1 | Atualização do sistema | apt update/upgrade/full-upgrade, Snap, Flatpak, firmware, verificação de reboot |
| 2 | Limpeza do sistema | autoremove com simulação e confirmação, cache APT, thumbnails, temporários, journalctl, Snap, espaço |
| 3 | Correção de pacotes | dpkg configure, fix broken, apt check, fix missing, hold, diagnóstico de locks (sem remover), backup do status dpkg |
| 4 | Diagnóstico de rede | interfaces, rotas, DNS, ping, NM, Wi-Fi, SSH, teste de velocidade, netplan (gerar/validar sem aplicar) |
| 5 | Diagnóstico de disco | df, lsblk, blkid, mount, inodes, SMART, TRIM, USB, PCI, DMI, temperatura |
| 6 | Diagnóstico CPU/Memória | free, uptime, lscpu, top memória/CPU, swap, zumbis, carga, htop, matar processo, bateria, I/O wait |
| 7 | Logs e erros | journalctl err/warning, dmesg, apt logs, auth, serviços falhos, exportar logs, busca personalizada |
| 8 | Serviços e inicialização | failed, running, enabled, consultar, restart, enable/disable com bloqueio de serviços críticos, systemd-analyze |
| 9 | Segurança | UFW, portas, usuários, logins, atualizações de segurança (listar), permissões, AppArmor, integridade de pacotes |
| 10 | Relatório do sistema | Gera arquivo `.txt` privado com resumo das informações coletadas |
| 11 | Ferramentas extras | Instalar pacotes, ncdu, htop, lshw, inxi, backups, neofetch, dry-run, Docker |
| 12 | Otimização e performance | sysctl (BBR/buffers/swappiness), Wi-Fi powersave, ZRAM+earlyoom, zswap no GRUB, fstrim.timer, amd64v3, comando `sysup` |
| 13 | Instalação de aplicativos | Chrome, FDM, LinuxToys, VirtualBox, Flatpaks (escritório/dev/utilitários/internet/jogos), dev tools, CLI modernas, codecs, Mesa/Vulkan, PPA Kisak, Nala, Oh My Posh |
| 14 | Configurações de sistema | Locale pt_BR + fuso, ajustes GNOME/Mutter, extensões, tema Conflux, DNS Cloudflare, regra LocalSend, baseline de segurança |
| 15 | Hardware específico | Perfil Tuned (Ryzen 5 3500U), amdgpu `ppfeaturemask`, grupos video/render, radeontop/lm-sensors |

---

## Instalação

```bash
chmod +x sysnux.sh
sudo ./sysnux.sh
```

## Uso

### Modo interativo
```bash
sudo ./sysnux.sh
```
Navegue pelos menus numéricos. `0` volta ao menu anterior. No menu principal, `16` sai. Ctrl-D (EOF) encerra o menu atual.

### Modo cron
O modo `--cron-mode` e agendamento automático foram **desativados por segurança**. O Sysnux exige revisão interativa para ações que alteram pacotes/estado do sistema.

### Relatório
O relatório é salvo no diretório atual (ou em `$MANUTENCAO_REPORT_DIR`) como `relatorio-sysnux-<HOSTNAME>-<DATA>-<SUFIXO>.txt`, com permissões privadas.

---

## Segurança

- **Sem `eval`:** comandos executados com argumentos separados.
- **Validação de entrada:** regex para nomes de pacotes/serviços, tamanho do journalctl e seleção de menus.
- **Confirmações:** ações críticas/destrutivas pedem confirmação; algumas exigem confirmação textual (`EU ENTENDO`/texto específico).
- **Dry-run (simulação):** ativável no Módulo 11 (opção 9). Alterações de sistema e arquivos de saída são ignoradas; consultas de leitura podem executar.
- **Arquivos privados:** `umask 077`, `mktemp`, logs/backups/relatórios com permissões restritas.
- **Sem remoção de locks:** o Sysnux não remove locks do apt/dpkg.
- **Sem restauração do dpkg status:** o backup em `/var/backups` é apenas para diagnóstico.
- **Proteções operacionais:** bloqueio de desativação de serviços críticos; aviso/bloqueio ao ativar UFW em sessão SSH detectada (quando aplicável); reinício/encerramento de processos com confirmação.

### Módulo 12–15 (alto impacto)
Os módulos de otimização, instalação de apps, configurações e hardware aplicam mudanças de sistema (sysctl, GRUB, DNS, UFW, PPA, gsettings, initramfs). Faça backup/snapshot antes e use o dry-run quando possível.

---

## Estrutura do projeto

```
Sysnux/
└── Scripts - Ubuntu/
    ├── sysnux.sh       # Script principal
    ├── README.md       # Este arquivo
    └── COMO-USAR.md    # Guia prático
```

### Arquivos gerados
- `/var/log/sysnux.log` — log de operações (privado)
- `relatorio-sysnux-<HOST>-<DATA>-<SUFIXO>.txt` — relatório (privado)
- `logs-sistema-<HOST>-<DATA>-<SUFIXO>.tar.gz` — exportação de logs (privada)
- `pacotes-instalados-<HOST>-<DATA>-<SUFIXO>.txt` — backup da lista de pacotes
- `repositorios-backup-<HOST>-<DATA>-<SUFIXO>.tar.gz` — backup de `/etc/apt`
- `/var/backups/dpkg-status-backup-<DATA>-<SUFIXO>.txt` — backup do status dpkg (diagnóstico)
- `/var/backups/sysnux/<DATA>-<PID>-<RANDOM>/` — backups de configs editadas
- `/usr/local/bin/sysup` — atalho de atualização (opcional, módulo 12)

---

## Changelog

### 1.1.3
- Removida dependência de `bc` (awk para carga/temperatura); parse de load tolerante a locale.
- Detecção de processos zumbis `Z+`/`Zs`.
- `testar_ping` tolera gateway vazio.
- `status_ssh` usa uma única unit existente.
- Detecção de servidor por pacote instalado.
- Tema Conflux: limpeza de temporário em falhas e checagem real de `gsettings writable`.

### 1.1.2
- `log_ok` só após sucesso real; em dry-run exibe prefixo `[DRY-RUN]`.

### 1.1.1
- Módulos 12–15 ligados ao menu (16 opções no principal).
- Definidas `log_ok`/`log_err` e removidas duplicações.
- Dry-run estendido a escritas diretas; corrigida recursão de `verificar_integridade`.
- Downloads de terceiros em temporários privados (`mktemp`).
- EOF (Ctrl-D) encerra menus.
- Baseline de segurança bloqueia UFW via SSH (como Módulo 9).

### 1.1.0
- Removidos cron/automação e agendamento.
- Removidas remoção de locks e restauração do status dpkg.
- Endurecidos dry-run, confirmações, permissões e execução sem `eval`.
- Corrigidos cálculos de velocidade e I/O wait.

### 1.0.0
- Versão inicial (11 módulos).

---

## Licença

MIT License. Veja o texto de licença no histórico do projeto/repositório, se aplicável.
