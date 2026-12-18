#!/usr/bin/env bash
# =============================================================================
# Sysnux
# =============================================================================
#
# Nome:            sysnux.sh
# Versão:          1.1.3
# Autor:           Técnico de Informática
# Compatibilidade: Ubuntu 24.04 LTS ou superior e derivados compatíveis
# Licença:         MIT
#
# Descrição:
#   Ferramenta interativa de manutenção e diagnóstico para sistemas Ubuntu.
#   Organiza atualização, limpeza, correção de pacotes, diagnósticos de
#   rede e hardware, segurança, serviços e ferramentas em 15 módulos.
#   Gera relatórios e registra a atividade em log. Ações de maior impacto
#   exigem revisão e confirmação do usuário.
#
# Aviso de responsabilidade:
#   Este script é fornecido como está, sem garantias. O usuário é
#   responsável por revisar e testar em ambiente controlado antes de
#   usar em produção. O autor não se responsabiliza por danos causados
#   pelo uso indevido do script.
#
# Uso interativo:
#   sudo ./sysnux.sh
#   Simulação: Menu 11 (Ferramentas) > opção 9
#
# -----------------------------------------------------------------------------
# ESTRUTURA DO ARQUIVO (índice de navegação):
#
#   1. CONFIGURAÇÃO INICIAL ......... set -o pipefail, umask, traps, variáveis
#                                      globais e cores ANSI.
#   2. FUNÇÕES UTILITÁRIAS .......... logging (log_*), verificações, execução
#                                      segura (executar_comando), dry-run,
#                                      backup, flatpak, PPA, confirmações.
#   3. MÓDULO 1 .................... Atualização do sistema.
#   4. MÓDULO 2 .................... Limpeza do sistema.
#   5. MÓDULO 3 .................... Correção de pacotes quebrados.
#   6. MÓDULO 4 .................... Diagnóstico de rede.
#   7. MÓDULO 5 .................... Diagnóstico de disco e armazenamento.
#   8. MÓDULO 6 .................... Diagnóstico de memória, CPU e processos.
#   9. MÓDULO 7 .................... Logs e erros do sistema.
#  10. MÓDULO 8 .................... Serviços e inicialização.
#  11. MÓDULO 9 .................... Segurança básica.
#  12. MÓDULO 10 ................... Relatório completo do sistema.
#  13. MÓDULO 11 ................... Ferramentas extras para técnico.
#  14. MÓDULO 12 ................... Otimização e performance.
#  15. MÓDULO 13 ................... Instalação de aplicativos.
#  16. MÓDULO 14 ................... Configurações de sistema.
#  17. MÓDULO 15 ................... Hardware específico.
#  18. MENU PRINCIPAL + EXECUÇÃO ... exibir_menu_principal e laço principal.
#
# =============================================================================

# =============================================================================
# CONFIGURAÇÃO INICIAL
# =============================================================================

set -o pipefail
umask 077

TEMP_DIRS=()
cleanup() {
    local dir
    for dir in "${TEMP_DIRS[@]}"; do
        [[ -d "$dir" ]] && rm -rf -- "$dir"
    done
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Variáveis globais
LOG_FILE="/var/log/sysnux.log"
REPORT_DIR="${MANUTENCAO_REPORT_DIR:-.}"
DATE_NOW=$(date '+%Y-%m-%d %H:%M:%S')  # used only for relatório filename; cabecalho uses live date
DATE_FILE=$(date '+%Y%m%d_%H%M%S')
HOSTNAME=$(hostname)
USUARIO_ORIGINAL="${SUDO_USER:-${USER}}"
DRY_RUN=false
SCRIPT_VERSAO="1.1.3"

# Cores ANSI
VERMELHO='\033[0;31m'
VERDE='\033[0;32m'
AMARELO='\033[1;33m'
AZUL='\033[0;34m'
CIANO='\033[0;36m'
MAGENTA='\033[0;35m'
BRANCO='\033[1;37m'
NEGRITO='\033[1m'
RESET='\033[0m'

# =============================================================================
# FUNÇÕES UTILITÁRIAS
# =============================================================================

# Função: log_info
# Registra mensagem informativa no log e exibe no terminal em verde.
log_info() {
    local mensagem="$1"
    echo -e "${VERDE}[INFO]${RESET} ${mensagem}"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [INFO] ${mensagem}" >> "$LOG_FILE"
}

# Função: comando_existe
# Verifica se um comando está disponível no sistema.
comando_existe() {
    command -v "$1" &>/dev/null
}

# Função: pkg_installed
# Verifica se um pacote está instalado via dpkg.
pkg_installed() {
    local pkg="$1"
    [[ -n "$pkg" ]] || return 1
    dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null | grep -qx 'installed'
}

# Função: pkg_available
# Verifica se um pacote está disponível nos repositórios APT.
pkg_available() {
    local pkg="$1"
    [[ -n "$pkg" ]] || return 1
    apt-cache show "$pkg" >/dev/null 2>&1
}

# Função: apt_install_packages
# Instala pacotes via APT, pulando os já instalados.
apt_install_packages() {
    local -a pkgs=("$@") missing=()
    local p
    [[ ${#pkgs[@]} -eq 0 ]] && { log_warn "Nenhum pacote informado."; return 0; }

    for p in "${pkgs[@]}"; do
        if pkg_installed "$p"; then
            log_info "Já instalado: $p"
        else
            missing+=("$p")
        fi
    done
    [[ ${#missing[@]} -eq 0 ]] && { log_ok "Nenhum pacote novo para instalar."; return 0; }

    executar_comando "apt update" apt update
    executar_comando "Instalando pacotes: ${missing[*]}" apt install -y "${missing[@]}"
}

# Função: apt_install_available_packages
# Instala apenas pacotes disponíveis; reporta indisponíveis.
apt_install_available_packages() {
    local -a pkgs=("$@") available=() unavailable=()
    local p
    [[ ${#pkgs[@]} -eq 0 ]] && { log_warn "Nenhum pacote informado."; return 0; }

    executar_comando "apt update" apt update
    for p in "${pkgs[@]}"; do
        if pkg_installed "$p"; then
            log_info "Já instalado: $p"
            continue
        fi
        if pkg_available "$p"; then
            available+=("$p")
        else
            unavailable+=("$p")
        fi
    done

    [[ ${#unavailable[@]} -gt 0 ]] && log_warn "Pacotes indisponíveis: ${unavailable[*]}"

    if [[ ${#available[@]} -eq 0 ]]; then
        [[ ${#unavailable[@]} -eq 0 ]] && { log_ok "Nada a instalar."; return 0; }
        log_warn "Nenhum pacote novo disponível para instalar."
        return 0
    fi

    executar_comando "Instalando pacotes disponíveis: ${available[*]}" apt install -y "${available[@]}"
}

# -----------------------------------------------------------------------------
# Função: assegurar_ferramenta
# Garante que uma ferramenta esteja disponível, evitando duplicar o mesmo bloco
# em várias funções de diagnóstico. Se o comando já existe, não faz nada.
# Caso contrário, informa o pacote APT, oferece instalá-lo (respeitando o modo
# simulação) e, quando a instalação é concluída, reexecuta a função de callback.
#
# Códigos de retorno:
#   0 = comando já disponível (nada a fazer).
#   1 = instalação não realizada (negada, dry-run ou falha) -> o chamador deve
#       apenas exibir a pausa final.
#   2 = instalação concluída e <funcao_callback> reexecutada -> o chamador deve
#       retornar imediatamente (evita uma segunda pausa redundante).
#
# Uso: assegurar_ferramenta "<rótulo exibido>" "<pacote APT>" "<funcao_callback>"
# -----------------------------------------------------------------------------
assegurar_ferramenta() {
    local rotulo="$1" pacote="$2" funcao="$3"
    echo -e "${AMARELO}${rotulo} não instalado.${RESET}"
    if ! confirmar_acao "Deseja instalar ${rotulo}?"; then
        return 1
    fi
    if [[ "$DRY_RUN" == true ]]; then
        executar_comando "Instalar ${rotulo}" apt install -y "$pacote"
        return 1
    fi
    if executar_comando "Instalar ${rotulo}" apt install -y "$pacote"; then
        "$funcao"
        return 2
    fi
    return 1
}

# Função: ensure_flatpak_ready
# Garante que Flatpak e Flathub estão configurados.
ensure_flatpak_ready() {
    if ! comando_existe flatpak; then
        log_warn "Flatpak não está instalado."
        if confirmar_acao "Deseja instalar Flatpak agora?"; then
            apt_install_packages flatpak || return 1
        else
            log_err "Flatpak é necessário para esta ação."
            return 1
        fi
    fi
    if ! flatpak remotes --system --columns=name 2>/dev/null | grep -qx 'flathub'; then
        log_info "Configurando Flathub (system)..."
        executar_comando "Configurar repositório Flathub (system)" flatpak remote-add --if-not-exists --system flathub https://dl.flathub.org/repo/flathub.flatpakrepo || {
            log_err "Falha ao configurar Flathub."; return 1;
        }
    fi
}

# Função: flatpak_install_app
# Instala um aplicativo via Flatpak (Flathub).
flatpak_install_app() {
    local app_name="$1" app_id="$2"
    ensure_flatpak_ready || return 1
    if flatpak info --system "$app_id" >/dev/null 2>&1 || flatpak info --user "$app_id" >/dev/null 2>&1; then
        log_ok "$app_name já está instalado ($app_id)."
        return 0
    fi
    if confirmar_acao "Deseja instalar $app_name ($app_id) via Flathub?"; then
        executar_comando "Instalar $app_name via Flatpak" flatpak install -y --system flathub "$app_id"
    else
        log_info "Cancelado: $app_name"
    fi
}

# Função: add_ppa_safe
# Adiciona PPA com rollback se apt-get update falhar.
add_ppa_safe() {
    local ppa="$1"
    apt_install_packages software-properties-common ca-certificates gnupg || return 1
    if [[ "$DRY_RUN" != true ]] && ! comando_existe add-apt-repository; then
        log_err "add-apt-repository não encontrado."
        return 1
    fi

    log_info "Adicionando PPA: $ppa"
    if ! executar_comando "Adicionar PPA $ppa" add-apt-repository -y "$ppa"; then
        log_err "Falha ao adicionar PPA: $ppa"
        return 1
    fi

    if ! executar_comando "apt update após PPA" apt update; then
        log_err "apt update falhou após adicionar PPA. Removendo PPA..."
        executar_comando "Remover PPA (rollback) $ppa" add-apt-repository -y -r "$ppa" || log_warn "Não foi possível remover PPA automaticamente."
        return 1
    fi
}

# Função: backup_file
# Faz backup de um arquivo de configuração.
backup_file() {
    local src="$1"
    [[ -e "$src" ]] || return 0
    if [[ "$DRY_RUN" == true ]]; then
        log_info "[DRY-RUN] Backup não criado: $src"
        return 0
    fi
    local backup_dir="/var/backups/sysnux/$(date +%Y%m%d-%H%M%S)-$$-$RANDOM"
    mkdir -p -- "$backup_dir" || { log_err "Falha ao criar diretório de backup: $backup_dir"; return 1; }
    local safe_name
    safe_name="$(printf '%s' "$src" | sed 's#/#_#g')"
    cp -a -- "$src" "$backup_dir/${safe_name}.bak" || { log_err "Falha ao preservar a configuração: $src"; return 1; }
    log_info "Backup: $src -> $backup_dir/${safe_name}.bak"
}

# Função: write_root_file
# Escreve o stdin no arquivo de destino (root); respeita o dry-run (não grava nada).
write_root_file() {
    local destino="$1"
    if [[ "$DRY_RUN" == true ]]; then
        log_info "[DRY-RUN] Conteúdo não gravado em: $destino"
        cat >/dev/null
        return 0
    fi
    tee -- "$destino" >/dev/null
}

# Função: home_do_usuario_original
# Retorna o diretório home real do usuário original (getent), com fallback clássico.
home_do_usuario_original() {
    local home_detectado
    home_detectado=$(getent passwd "$USUARIO_ORIGINAL" 2>/dev/null | cut -d: -f6)
    if [[ -n "$home_detectado" ]]; then
        printf '%s' "$home_detectado"
    else
        printf '/home/%s' "$USUARIO_ORIGINAL"
    fi
}

# Função: run_as_target_user
# Executa comando como usuário alvo (para gsettings, systemctl --user, etc.)
run_as_target_user() {
    local uid bus cmd_exibicao
    if [[ "$DRY_RUN" == true ]]; then
        printf -v cmd_exibicao '%q ' "$@"
        log_info "[DRY-RUN] Como $USUARIO_ORIGINAL executaria: ${cmd_exibicao% }"
        return 0
    fi
    uid=$(id -u "$USUARIO_ORIGINAL" 2>/dev/null || true)
    [[ -n "$uid" ]] || { log_err "Não foi possível determinar UID de $USUARIO_ORIGINAL"; return 1; }
    bus="/run/user/$uid/bus"
    if [[ ! -S "$bus" ]]; then
        log_warn "Sessão de usuário não encontrada ($bus). Execute logado no desktop como $USUARIO_ORIGINAL."
        return 1
    fi
    sudo -u "$USUARIO_ORIGINAL" \
        HOME="$(home_do_usuario_original)" \
        USER="$USUARIO_ORIGINAL" \
        LOGNAME="$USUARIO_ORIGINAL" \
        XDG_RUNTIME_DIR="/run/user/$uid" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" \
        "$@"
}

# Função: has_amd_gpu
# Verifica se há GPU AMD no sistema.
has_amd_gpu() {
    comando_existe lspci || return 1
    lspci 2>/dev/null | grep -qiE 'amd|radeon|advanced micro devices'
}

# Função: confirmar_acao
# Solicita confirmação ao usuário (s/n).
# Retorna 0 se confirmado, 1 se negado.
confirmar_acao() {
    local mensagem="${1:-Tem certeza que deseja continuar?}"
    local resposta
    while true; do
        echo -e "${AMARELO}${mensagem} (s/N):${RESET} "
        read -r resposta || return 1
        case "${resposta,,}" in
            s|sim) return 0 ;;
            n|nao|não|"") return 1 ;;
            *) echo -e "${VERMELHO}Responda 's' para sim ou 'n' para não.${RESET}" ;;
        esac
    done
}

# Função: confirmar_texto
# Solicita confirmação textual obrigatória.
confirmar_texto() {
    local texto_esperado="$1"
    local mensagem="${2:-Digite '$texto_esperado' para confirmar (ou Enter para cancelar):}"
    local resposta
    echo -e "${VERMELHO}${NEGRITO}ATENÇÃO:${RESET} Esta ação é irreversível!"
    echo -e "$mensagem"
    read -r resposta || return 1
    if [[ "$resposta" == "$texto_esperado" ]]; then
        return 0
    else
        echo -e "${AMARELO}Confirmação textual não fornecida. Ação cancelada.${RESET}"
        log_info "Confirmação textual cancelada pelo usuário."
        return 1
    fi
}

# Função: log_warn
# Registra aviso no log e exibe no terminal em amarelo.
log_warn() {
    local mensagem="$1"
    echo -e "${AMARELO}[AVISO]${RESET} ${mensagem}"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [AVISO] ${mensagem}" >> "$LOG_FILE"
}

# Função: log_error
# Registra erro no log e exibe no terminal em vermelho.
log_error() {
    local mensagem="$1"
    echo -e "${VERMELHO}[ERRO]${RESET} ${mensagem}"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERRO] ${mensagem}" >> "$LOG_FILE"
}

# Função: log_ok
# Registra mensagem de sucesso no log e exibe no terminal em verde.
log_ok() {
    local mensagem="$1"
    if [[ "${DRY_RUN:-false}" == true ]]; then
        mensagem="[DRY-RUN] $mensagem"
    fi
    echo -e "${VERDE}[OK]${RESET} ${mensagem}"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [OK] ${mensagem}" >> "$LOG_FILE"
}

# Função: log_err
# Alias de log_error (as chamadas existentes usam log_err).
log_err() {
    log_error "$@"
}

# Função: pausa
# Exibe mensagem e aguarda o usuário pressionar Enter.
pausa() {
    echo
    echo -e "${AZUL}Pressione Enter para continuar...${RESET}"
    read -r || true
}

# Função: cabecalho
# Exibe o cabeçalho principal com informações do sistema.
cabecalho() {
    clear
    local sistema_versao
    if [[ -f /etc/os-release ]]; then
        sistema_versao=$(grep -E '^PRETTY_NAME=' /etc/os-release | cut -d= -f2 | tr -d '"')
    else
        sistema_versao="Desconhecido"
    fi
    echo -e "${CIANO}╔══════════════════════════════════════════════════════════════════╗${RESET}"
    echo -e "${CIANO}║${RESET}        ${NEGRITO}Sysnux${RESET}        ${CIANO}║${RESET}"
    echo -e "${CIANO}╠══════════════════════════════════════════════════════════════════╣${RESET}"
    printf "${CIANO}║${RESET} Data: %-20s Versão: %-10s ${CIANO}║${RESET}\n" "$(date '+%Y-%m-%d %H:%M:%S')" "$SCRIPT_VERSAO"
    printf "${CIANO}║${RESET} Hostname: %-16.16s Usuário: %-15.15s ${CIANO}║${RESET}\n" "$HOSTNAME" "$USUARIO_ORIGINAL"
    printf "${CIANO}║${RESET} Sistema: %-39.39s ${CIANO}║${RESET}\n" "$sistema_versao"
    echo -e "${CIANO}╚══════════════════════════════════════════════════════════════════╝${RESET}"
    echo
}

# Função: verificar_root
# Verifica se o script está sendo executado como root.
verificar_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "Este script deve ser executado como root (sudo)."
        echo -e "${AMARELO}Uso correto: sudo ./sysnux.sh${RESET}"
        exit 1
    fi
}

# Função: verificar_ubuntu
# Verifica se o sistema é Ubuntu 24.04 ou derivado compatível.
verificar_ubuntu() {
    if [[ ! -f /etc/os-release ]]; then
        log_error "Arquivo /etc/os-release não encontrado. Sistema não suportado."
        exit 1
    fi

    local distro_id distro_versao
    distro_id=$(grep -E '^ID=' /etc/os-release | cut -d= -f2 | tr -d '"')
    distro_versao=$(grep -E '^VERSION_ID=' /etc/os-release | cut -d= -f2 | tr -d '"')

    if [[ "$distro_id" != "ubuntu" && "$distro_id" != "linuxmint" && "$distro_id" != "pop" && "$distro_id" != "elementary" && "$distro_id" != "zorin" ]]; then
        log_warn "Distribuição '$distro_id' pode não ser totalmente compatível."
        echo -e "${AMARELO}Recomendado: Ubuntu 24.04 LTS ou derivado.${RESET}"
        if ! confirmar_acao "Deseja continuar mesmo assim?"; then
            exit 0
        fi
    fi

    # Converte versão para número comparável (ex: 24.04 -> 2404)
    local versao_num
    versao_num=$(echo "$distro_versao" | awk -F. '{printf "%d%02d", $1, $2}')
    if [[ "$distro_id" == "ubuntu" && "$versao_num" -lt 2404 ]]; then
        log_warn "Versão $distro_versao é inferior à recomendada (24.04)."
        if ! confirmar_acao "Deseja continuar?"; then
            exit 0
        fi
    fi

    log_info "Sistema compatível detectado: $distro_id $distro_versao"
}

# Função: executar_comando
# Executa um comando com suporte a dry-run e logging.
# Uso: executar_comando "descrição" [--critico] comando [argumentos...]
executar_comando() {
    local descricao="$1"
    shift
    local modo="seguro"

    if [[ "${1:-}" == "--critico" ]]; then
        modo="critico"
        shift
    fi
    if (($# == 0)); then
        log_error "Nenhum comando informado para: $descricao"
        return 2
    fi

    local comando_exibicao
    printf -v comando_exibicao '%q ' "$@"
    comando_exibicao=${comando_exibicao% }

    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${AMARELO}[DRY-RUN]${RESET} $descricao"
        echo -e "${AMARELO}[DRY-RUN]${RESET} Comando: $comando_exibicao"
        log_info "[DRY-RUN] $descricao"
        return 0
    fi

    if [[ "$modo" == "critico" ]]; then
        echo -e "${VERMELHO}${NEGRITO}AÇÃO CRÍTICA:${RESET} $descricao"
        if ! confirmar_acao "Tem certeza que deseja executar esta ação?"; then
            log_info "Ação crítica cancelada pelo usuário: $descricao"
            return 0
        fi
    fi

    echo -e "${CIANO}[EXECUTANDO]${RESET} $descricao"
    log_info "Executando: $descricao"
    log_info "Comando: $comando_exibicao"

    if "$@" 2>&1 | tee -a "$LOG_FILE"; then
        echo -e "${VERDE}[OK]${RESET} Concluído: $descricao"
        log_info "Concluído com sucesso: $descricao"
        return 0
    else
        local codigo_saida=$?
        echo -e "${VERMELHO}[FALHOU]${RESET} $descricao (código: $codigo_saida)"
        log_error "Falhou: $descricao (código: $codigo_saida)"
        return "$codigo_saida"
    fi
}

# Função: ativar_dry_run
# Ativa ou desativa o modo simulação (dry-run).
ativar_dry_run() {
    if [[ "$DRY_RUN" == true ]]; then
        DRY_RUN=false
        log_info "Modo simulação desativado."
        echo -e "${VERDE}Modo simulação desativado.${RESET}"
    else
        DRY_RUN=true
        log_info "Modo simulação ativado."
        echo -e "${AMARELO}Modo simulação ativado. Alterações de sistema e arquivos de saída serão ignoradas.${RESET}"
    fi
    pausa
}

# Função: mostrar_espaco_atual
# Mostra o espaço em disco atual; os chamadores exibem o resultado DEPOIS da operação.
mostrar_espaco_atual() {
    local ponto_montagem="${1:-/}"
    echo
    echo -e "${CIANO}Espaço em disco antes:${RESET}"
    df -h "$ponto_montagem" | head -2
}

# Função: verificar_processo_apt
# Verifica se há processos apt/dpkg em execução.
verificar_processo_apt() {
    local processos
    processos=$(ps aux | grep -E '[a]pt|[d]pkg' 2>/dev/null)
    if [[ -n "$processos" ]]; then
        log_warn "Processos apt/dpkg em execução detectados:"
        echo "$processos"
        return 0
    fi
    return 1
}

# =============================================================================
# MÓDULO 1: ATUALIZAÇÃO DO SISTEMA
# =============================================================================

# Submenu de atualização
menu_atualizacao() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│              ATUALIZAÇÃO DO SISTEMA                       │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. apt update (atualizar lista de pacotes)               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. apt upgrade (revisar alterações antes de confirmar)   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. apt full-upgrade (atualização completa)                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Listar pacotes atualizáveis                            ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Atualizar Snap (se instalado)                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Atualizar Flatpak (se instalado)                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Atualizar Firmware (se disponível)                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Verificar necessidade de reinicialização               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Executar TODAS as atualizações (sequencial)             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-9]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) apt_update ;;
            2) apt_upgrade ;;
            3) apt_full_upgrade ;;
            4) listar_upgradable ;;
            5) atualizar_snap ;;
            6) atualizar_flatpak ;;
            7) atualizar_firmware ;;
            8) verificar_reboot ;;
            9) todas_atualizacoes ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

apt_update() {
    executar_comando "apt update" apt update
    pausa
}

apt_upgrade() {
    executar_comando "Atualizar pacotes (o APT solicitará confirmação)" apt upgrade
    pausa
}

apt_full_upgrade() {
    echo -e "${AMARELO}${NEGRITO}ATENÇÃO:${RESET} O full-upgrade pode instalar e remover pacotes."
    if confirmar_acao "Deseja continuar com o full-upgrade?"; then
        executar_comando "apt full-upgrade (o APT solicitará confirmação)" apt full-upgrade
    fi
    pausa
}

listar_upgradable() {
    echo
    echo -e "${CIANO}Pacotes com atualização disponível:${RESET}"
    apt list --upgradable 2>/dev/null
    echo
    log_info "Listagem de pacotes atualizáveis exibida."
    pausa
}

atualizar_snap() {
    if comando_existe snap; then
        executar_comando "Atualizar Snap" snap refresh
    else
        echo -e "${AMARELO}Snap não está instalado. Ignorando.${RESET}"
        log_info "Snap não instalado, pulando atualização."
    fi
    pausa
}

atualizar_flatpak() {
    if comando_existe flatpak; then
        executar_comando "Atualizar Flatpak" flatpak update -y
    else
        echo -e "${AMARELO}Flatpak não está instalado. Ignorando.${RESET}"
        log_info "Flatpak não instalado, pulando atualização."
    fi
    pausa
}

atualizar_firmware() {
    if comando_existe fwupdmgr; then
        echo -e "${CIANO}Verificando atualizações de firmware...${RESET}"
        executar_comando "Atualizar firmware (fwupdmgr refresh)" fwupdmgr refresh
        executar_comando "Atualizar firmware (fwupdmgr update)" fwupdmgr update
    else
        echo -e "${AMARELO}fwupd não está instalado. Ignorando.${RESET}"
        log_info "fwupd não instalado, pulando atualização de firmware."
    fi
    pausa
}

verificar_reboot() {
    echo
    if [[ -f /var/run/reboot-required ]]; then
        echo -e "${AMARELO}${NEGRITO}REINICIALIZAÇÃO NECESSÁRIA:${RESET} O sistema precisa ser reiniciado."
        log_warn "Reinicialização necessária detectada (/var/run/reboot-required)."
        if confirmar_acao "Deseja reiniciar o sistema agora?"; then
            executar_comando "Reinicializar sistema" --critico reboot
        fi
    else
        echo -e "${VERDE}Nenhuma reinicialização necessária.${RESET}"
        log_info "Nenhuma reinicialização necessária."
    fi
    pausa
}

todas_atualizacoes() {
    echo -e "${NEGRITO}${CIANO}Executando todas as atualizações disponíveis...${RESET}"
    log_info "Iniciando atualização completa do sistema."
    apt_update
    apt_upgrade
    atualizar_snap
    atualizar_flatpak
    atualizar_firmware
    verificar_reboot
    echo -e "${CIANO}Sequência de atualizações finalizada. Confira as mensagens e o log para verificar falhas.${RESET}"
    log_info "Sequência de atualização finalizada; verificar resultados individuais no log."
    pausa
}

# =============================================================================
# MÓDULO 2: LIMPEZA DO SISTEMA
# =============================================================================

menu_limpeza() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│                   LIMPEZA DO SISTEMA                      │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Simular e revisar apt autoremove --purge              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. apt autoclean + clean (limpar cache APT)              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Limpar thumbnails do usuário                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Limpar arquivos temporários                           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Limpar logs do journalctl                             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Mostrar espaço em disco (df -h)                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Mostrar maiores diretórios em /var                    ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Limpar versões antigas de Snap                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Executar TODAS as limpezas (sequencial)                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-9]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) limpeza_autoremove ;;
            2) limpeza_apt_clean ;;
            3) limpeza_thumbnails ;;
            4) limpeza_temporarios ;;
            5) limpeza_journal ;;
            6) mostrar_espaco ;;
            7) maiores_diretorios_var ;;
            8) limpeza_snap ;;
            9) todas_limpezas ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

limpeza_autoremove() {
    mostrar_espaco_atual
    echo -e "${AMARELO}Prévia dos pacotes que o APT propõe remover:${RESET}"
    if apt-get --simulate autoremove --purge; then
        if confirmar_acao "Revisou a lista acima e deseja remover esses pacotes?"; then
            executar_comando "apt autoremove --purge (sem confirmação automática)" apt autoremove --purge
        fi
    else
        log_error "Não foi possível simular o autoremove; nenhuma remoção foi executada."
        echo -e "${VERMELHO}A simulação falhou. Nenhum pacote foi removido.${RESET}"
    fi
    echo
    df -h /
    pausa
}

limpeza_apt_clean() {
    mostrar_espaco_atual /
    executar_comando "apt autoclean" apt autoclean
    executar_comando "apt clean" apt clean
    echo
    df -h /
    pausa
}

limpeza_thumbnails() {
    local thumb_dir="/home/${USUARIO_ORIGINAL}/.cache/thumbnails"
    if [[ -d "$thumb_dir" ]]; then
        local tamanho
        tamanho=$(du -sh "$thumb_dir" 2>/dev/null | awk '{print $1}')
        echo -e "${CIANO}Tamanho atual dos thumbnails: ${tamanho}${RESET}"
        if confirmar_acao "Deseja limpar o cache de thumbnails do usuário $USUARIO_ORIGINAL?"; then
            executar_comando "Limpar thumbnails" find "$thumb_dir" -type f -delete
        fi
    else
        echo -e "${AMARELO}Diretório de thumbnails não encontrado para o usuário $USUARIO_ORIGINAL.${RESET}"
    fi
    pausa
}

limpeza_temporarios() {
    if comando_existe systemd-tmpfiles; then
        executar_comando "Limpar arquivos temporários (systemd-tmpfiles)" systemd-tmpfiles --clean
    else
        echo -e "${AMARELO}systemd-tmpfiles não disponível; limpeza automática de /tmp foi evitada.${RESET}"
    fi
    pausa
}

limpeza_journal() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│                LIMPEZA DE LOGS (journalctl)                │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Manter últimos 7 dias                                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Manter últimos 14 dias                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Definir tamanho máximo personalizado                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Mostrar uso atual do journalctl                      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar                                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-4]:${RESET} "
        read -r opcao_j || break

        case "$opcao_j" in
            1)
                executar_comando "Manter 7 dias de logs" journalctl --vacuum-time=7d
                pausa
                ;;
            2)
                executar_comando "Manter 14 dias de logs" journalctl --vacuum-time=14d
                pausa
                ;;
            3)
                echo -ne "${CIANO}Digite o tamanho máximo (ex: 500M, 2G):${RESET} "
                read -r tamanho_j
                if [[ -n "$tamanho_j" ]]; then
                    if [[ "$tamanho_j" =~ ^[0-9]+[MG]?$ ]]; then
                        executar_comando "Limitar logs a $tamanho_j" journalctl "--vacuum-size=$tamanho_j"
                    else
                        echo -e "${VERMELHO}Formato inválido. Use números com sufixo opcional M ou G (ex: 500M, 2G).${RESET}"
                    fi
                fi
                pausa
                ;;
            4)
                echo
                journalctl --disk-usage
                pausa
                ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

mostrar_espaco() {
    echo
    echo -e "${CIANO}Espaço em disco:${RESET}"
    df -h
    echo
    echo -e "${CIANO}Uso de inodes:${RESET}"
    df -ih
    pausa
}

maiores_diretorios_var() {
    echo
    echo -e "${CIANO}Maiores diretórios em /var:${RESET}"
    du -sh /var/* 2>/dev/null | sort -rh | head -20
    pausa
}

limpeza_snap() {
    if comando_existe snap; then
        echo -e "${CIANO}Removendo versões antigas de Snap...${RESET}"
        if confirmar_acao "Remover todas as revisões desativadas do Snap?"; then
            executar_comando "Remover revisões desativadas do Snap" limpar_revisoes_snap
        fi
    else
        echo -e "${AMARELO}Snap não está instalado.${RESET}"
    fi
    pausa
}

limpar_revisoes_snap() {
    local lista_snap
    lista_snap=$(snap list --all) || return 1
    while read -r nome revisao; do
        [[ -n "$nome" && -n "$revisao" ]] || continue
        snap remove "$nome" --revision="$revisao" || return 1
    done < <(awk '/disabled/ {print $1, $3}' <<< "$lista_snap")
}

todas_limpezas() {
    echo -e "${NEGRITO}${CIANO}Executando todas as limpezas...${RESET}"
    log_info "Iniciando limpeza completa do sistema."
    mostrar_espaco_atual /
    limpeza_autoremove
    limpeza_apt_clean
    limpeza_thumbnails
    limpeza_temporarios
    limpeza_snap
    echo
    echo -e "${CIANO}Sequência de limpeza finalizada. Confira as mensagens e o log para verificar falhas.${RESET}"
    df -h /
    log_info "Sequência de limpeza finalizada; verificar resultados individuais no log."
    pausa
}

# =============================================================================
# MÓDULO 3: CORREÇÃO DE PACOTES QUEBRADOS E SISTEMA COM PROBLEMA
# =============================================================================

menu_correcao_pacotes() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│              CORREÇÃO DE PACOTES QUEBRADOS                 │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. dpkg --configure -a (configurar pacotes pendentes)     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. apt --fix-broken install (corrigir dependências)       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. apt-get check (verificar pacotes)                      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. apt update --fix-missing                                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Verificar pacotes em hold                              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Remover hold de um pacote (digitar nome)               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Verificar locks do apt/dpkg (sem removê-los)          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Fazer backup do status do dpkg                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Executar correção completa (sequencial)                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-9]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) dpkg_configure ;;
            2) fix_broken ;;
            3) apt_check ;;
            4) fix_missing ;;
            5) verificar_hold ;;
            6) remover_hold ;;
            7) verificar_locks_apt ;;
            8) menu_backup_dpkg ;;
            9) correcao_completa ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

dpkg_configure() {
    executar_comando "dpkg --configure -a" dpkg --configure -a
    pausa
}

fix_broken() {
    executar_comando "apt --fix-broken install" apt --fix-broken install
    pausa
}

apt_check() {
    echo
    echo -e "${CIANO}Verificando pacotes com apt-get check:${RESET}"
    apt-get check
    echo
    pausa
}

fix_missing() {
    executar_comando "apt update --fix-missing" apt update --fix-missing
    pausa
}

verificar_hold() {
    echo
    echo -e "${CIANO}Pacotes em hold:${RESET}"
    if comando_existe apt-mark; then
        apt-mark showhold 2>/dev/null
    else
        echo -e "${AMARELO}apt-mark não disponível.${RESET}"
    fi
    pausa
}

remover_hold() {
    echo -ne "${CIANO}Digite o nome do pacote para remover o hold:${RESET} "
    read -r pacote_hold
    if [[ -n "$pacote_hold" ]]; then
        if [[ "$pacote_hold" =~ ^[a-zA-Z0-9][a-zA-Z0-9.+_-]*$ ]]; then
            if confirmar_acao "Remover hold do pacote '$pacote_hold'?"; then
                executar_comando "Remover hold de $pacote_hold" apt-mark unhold "$pacote_hold"
            fi
        else
            echo -e "${VERMELHO}Nome de pacote inválido. Use apenas letras, números, pontos e sinais de +, _, -.${RESET}"
        fi
    else
        echo -e "${AMARELO}Nenhum pacote informado.${RESET}"
    fi
    pausa
}

verificar_locks_apt() {
    echo
    echo -e "${CIANO}Verificando arquivos de lock do apt/dpkg (sem removê-los)...${RESET}"

    local locks=(
        "/var/lib/dpkg/lock"
        "/var/lib/dpkg/lock-frontend"
        "/var/cache/apt/archives/lock"
    )

    local lock_encontrado=false
    for lock in "${locks[@]}"; do
        if [[ -e "$lock" ]]; then
            echo -e "${CIANO}Arquivo presente: $lock${RESET}"
            lock_encontrado=true
            if comando_existe fuser && fuser "$lock" >/dev/null 2>&1; then
                echo -e "${AMARELO}Processo usando o arquivo:${RESET}"
                fuser -v "$lock" 2>&1
            fi
        fi
    done

    if [[ "$lock_encontrado" == false ]]; then
        echo -e "${VERDE}Nenhum arquivo de lock encontrado.${RESET}"
        pausa
        return 0
    fi

    if verificar_processo_apt; then
        echo -e "${AMARELO}Há processos apt/dpkg ativos. Aguarde a conclusão antes de tentar novamente.${RESET}"
    else
        echo -e "${AMARELO}A presença do arquivo não significa que o lock está ativo; esses arquivos normalmente permanecem no disco.${RESET}"
        echo -e "${AMARELO}Não os remova. Se o APT ainda reportar erro, verifique o processo responsável e use a recuperação documentada do dpkg.${RESET}"
    fi
    log_info "Verificação de locks concluída; nenhum arquivo foi removido."
    pausa
}

menu_backup_dpkg() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│                    BACKUP DO DPKG                          │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Fazer backup do /var/lib/dpkg/status                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar                                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-1]:${RESET} "
        read -r opcao_dpkg || break

        case "$opcao_dpkg" in
            1)
                local backup_path
                if [[ "$DRY_RUN" == true ]]; then
                    executar_comando "Criar diretório /var/backups" mkdir -p /var/backups
                    executar_comando "Backup do dpkg status" install -m 600 /var/lib/dpkg/status "/var/backups/dpkg-status-backup-${DATE_FILE}-<sufixo>.txt"
                    echo -e "${AMARELO}Simulação: o backup não foi criado.${RESET}"
                elif executar_comando "Criar diretório /var/backups" mkdir -p /var/backups &&
                    backup_path=$(mktemp --suffix=.txt "/var/backups/dpkg-status-backup-${DATE_FILE}-XXXXXX"); then
                    if executar_comando "Backup do dpkg status" install -m 600 /var/lib/dpkg/status "$backup_path"; then
                        log_info "Backup dpkg criado em: $backup_path"
                        echo -e "${VERDE}Backup criado: $backup_path${RESET}"
                    else
                        rm -f -- "$backup_path"
                        echo -e "${VERMELHO}Falha ao criar backup do dpkg.${RESET}"
                    fi
                else
                    echo -e "${VERMELHO}Falha ao criar backup do dpkg.${RESET}"
                fi
                pausa
                ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

correcao_completa() {
    echo -e "${NEGRITO}${CIANO}Executando correção completa do sistema...${RESET}"
    log_info "Iniciando correção completa de pacotes."
    dpkg_configure
    fix_broken
    apt_check
    fix_missing
    echo -e "${VERDE}Correção completa finalizada.${RESET}"
    if [[ -f /var/run/reboot-required ]]; then
        echo -e "${AMARELO}Reinicialização pode ser necessária.${RESET}"
    fi
    log_info "Correção completa de pacotes finalizada."
    pausa
}

# =============================================================================
# MÓDULO 4: DIAGNÓSTICO DE REDE
# =============================================================================

menu_rede() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│                  DIAGNÓSTICO DE REDE                       │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Mostrar interfaces de rede (ip addr)                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Mostrar rotas (ip route)                              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Mostrar DNS (resolvectl / resolv.conf)                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Testar ping (gateway, Cloudflare, Google)             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Testar resolução DNS                                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Status NetworkManager / netplan                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Reiniciar serviços de rede (com confirmação)          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Diagnóstico automático de rede                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Validar arquivos Netplan                              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  10. Diagnóstico Wi-Fi (nmcli / iw)                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  11. Status SSH e reinicialização                         ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  12. Testar velocidade de internet                         ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-12]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) mostrar_interfaces ;;
            2) mostrar_rotas ;;
            3) mostrar_dns ;;
            4) testar_ping ;;
            5) testar_dns ;;
            6) mostrar_networkmanager ;;
            7) reiniciar_servicos_rede ;;
            8) diagnostico_automatico_rede ;;
            9) validar_netplan ;;
            10) diagnosticar_wifi ;;
            11) status_ssh ;;
            12) testar_velocidade ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

mostrar_interfaces() {
    echo
    echo -e "${CIANO}Interfaces de rede:${RESET}"
    ip addr show 2>/dev/null || ifconfig 2>/dev/null || echo -e "${VERMELHO}Nenhum comando disponível.${RESET}"
    pausa
}

mostrar_rotas() {
    echo
    echo -e "${CIANO}Tabela de rotas:${RESET}"
    ip route show 2>/dev/null || route -n 2>/dev/null || echo -e "${VERMELHO}Nenhum comando disponível.${RESET}"
    pausa
}

mostrar_dns() {
    echo
    echo -e "${CIANO}Configuração DNS (resolvectl):${RESET}"
    if comando_existe resolvectl; then
        resolvectl status 2>/dev/null
    else
        echo -e "${AMARELO}resolvectl não disponível.${RESET}"
    fi
    echo
    echo -e "${CIANO}/etc/resolv.conf:${RESET}"
    cat /etc/resolv.conf 2>/dev/null || echo -e "${VERMELHO}Arquivo não encontrado.${RESET}"
    pausa
}

testar_ping() {
    local gateway
    gateway=$(ip route | awk '/default/ {print $3}' | head -1)
    echo
    if [[ -n "$gateway" ]]; then
        echo -e "${CIANO}Testando ping para o gateway ($gateway)...${RESET}"
        ping -c 2 "$gateway" &>/dev/null && echo -e "${VERDE}Gateway OK${RESET}" || echo -e "${VERMELHO}Gateway inacessível${RESET}"
    else
        echo -e "${AMARELO}Nenhum gateway padrão detectado (ip route sem default).${RESET}"
        log_warn "Diagnóstico de rede: sem rota padrão."
    fi
    echo
    echo -e "${CIANO}Testando ping para 1.1.1.1 (Cloudflare)...${RESET}"
    ping -c 2 1.1.1.1 &>/dev/null && echo -e "${VERDE}1.1.1.1 OK${RESET}" || echo -e "${VERMELHO}1.1.1.1 inacessível${RESET}"
    echo
    echo -e "${CIANO}Testando ping para 8.8.8.8 (Google)...${RESET}"
    ping -c 2 8.8.8.8 &>/dev/null && echo -e "${VERDE}8.8.8.8 OK${RESET}" || echo -e "${VERMELHO}8.8.8.8 inacessível${RESET}"
    pausa
}

testar_dns() {
    echo
    echo -e "${CIANO}Testando resolução DNS (ubuntu.com)...${RESET}"
    if comando_existe dig; then
        dig ubuntu.com +short 2>/dev/null | head -5
    elif comando_existe nslookup; then
        nslookup ubuntu.com 2>/dev/null | head -10
    else
        ping -c 1 ubuntu.com &>/dev/null && echo -e "${VERDE}DNS resolvido (ping OK)${RESET}" || echo -e "${VERMELHO}Falha na resolução DNS${RESET}"
    fi
    pausa
}

mostrar_networkmanager() {
    echo
    if comando_existe nmcli; then
        echo -e "${CIANO}Status NetworkManager:${RESET}"
        nmcli general status 2>/dev/null
        echo
        echo -e "${CIANO}Dispositivos:${RESET}"
        nmcli device status 2>/dev/null
    else
        echo -e "${AMARELO}nmcli não disponível.${RESET}"
    fi
    echo
    if comando_existe netplan; then
        echo -e "${CIANO}Status Netplan:${RESET}"
        netplan status 2>/dev/null || echo -e "${AMARELO}netplan status não disponível.${RESET}"
    fi
    pausa
}

reiniciar_servicos_rede() {
    echo
    if confirmar_acao "Reiniciar o NetworkManager?"; then
        executar_comando "Reiniciar NetworkManager" systemctl restart NetworkManager
    fi
    if comando_existe resolvectl; then
        if confirmar_acao "Reiniciar o systemd-resolved?"; then
            executar_comando "Reiniciar systemd-resolved" systemctl restart systemd-resolved
        fi
    fi
    pausa
}

diagnostico_automatico_rede() {
    echo
    echo -e "${NEGRITO}${CIANO}Diagnóstico automático de rede...${RESET}"
    log_info "Iniciando diagnóstico automático de rede."
    echo

    # Verifica se há IP
    local ip_valido
    ip_valido=$(ip -4 addr show | grep -oP '(?<=inet\s)\d+(\.\d+){3}' | grep -v '127.0.0.1')
    if [[ -z "$ip_valido" ]]; then
        echo -e "${VERMELHO}❌ Sem IP válido configurado (exceto loopback).${RESET}"
        log_error "Diagnóstico: sem IP válido."
    else
        echo -e "${VERDE}✅ IPs configurados:${RESET}"
        echo "$ip_valido"
    fi

    # Verifica rota padrão
    local gateway
    gateway=$(ip route | awk '/default/ {print $3}' | head -1)
    if [[ -z "$gateway" ]]; then
        echo -e "${VERMELHO}❌ Sem rota padrão definida.${RESET}"
        log_error "Diagnóstico: sem rota padrão."
    else
        echo -e "${VERDE}✅ Rota padrão: $gateway${RESET}"
        ping -c 1 "$gateway" &>/dev/null && echo -e "${VERDE}✅ Gateway acessível${RESET}" || echo -e "${VERMELHO}❌ Gateway inacessível${RESET}"
    fi

    # Verifica DNS
    if comando_existe resolvectl; then
        local dns_servers
        dns_servers=$(resolvectl dns 2>/dev/null | head -1)
        if [[ "$dns_servers" =~ ([0-9]{1,3}\.){3}[0-9]{1,3} ]]; then
            echo -e "${VERDE}✅ DNS configurado: $dns_servers${RESET}"
        else
            echo -e "${AMARELO}⚠ Nenhum servidor DNS IPv4 listado pelo resolvectl.${RESET}"
            log_warn "Diagnóstico: resolvectl não listou servidor DNS IPv4."
        fi
    fi
    ping -c 1 1.1.1.1 &>/dev/null && echo -e "${VERDE}✅ Internet OK (1.1.1.1)${RESET}" || echo -e "${VERMELHO}❌ Sem acesso à Internet${RESET}"

    # Verifica interface
    local interface_up
    interface_up=$(ip link show | grep -E 'state UP' | grep -v lo)
    if [[ -z "$interface_up" ]]; then
        echo -e "${VERMELHO}❌ Nenhuma interface ativa (excluindo loopback).${RESET}"
        log_error "Diagnóstico: interface desconectada."
    else
        echo -e "${VERDE}✅ Interfaces ativas:${RESET}"
        echo "$interface_up" | awk -F': ' '{print $2}'
    fi

    # Verifica NetworkManager
    if comando_existe nmcli; then
        local nm_status
        nm_status=$(nmcli general status 2>/dev/null | grep -c 'connected')
        if [[ "$nm_status" -eq 0 ]]; then
            echo -e "${VERMELHO}❌ NetworkManager pode estar parado.${RESET}"
            log_error "Diagnóstico: NetworkManager possivelmente parado."
        else
            echo -e "${VERDE}✅ NetworkManager ativo${RESET}"
        fi
    fi

    log_info "Diagnóstico automático de rede concluído."
    pausa
}

validar_netplan() {
    echo
    if [[ -d /etc/netplan ]]; then
        echo -e "${CIANO}Arquivos em /etc/netplan:${RESET}"
        ls -la /etc/netplan/ 2>/dev/null
        echo
        if comando_existe netplan; then
            echo -e "${CIANO}Validando e gerando a configuração sem aplicá-la à rede...${RESET}"
            if [[ "$DRY_RUN" == true ]]; then
                executar_comando "Validar configuração Netplan (sem aplicar)" netplan generate
                echo -e "${AMARELO}Simulação: a configuração não foi validada nem aplicada.${RESET}"
            elif executar_comando "Validar configuração Netplan (sem aplicar)" netplan generate; then
                echo -e "${VERDE}Validação concluída. A configuração não foi aplicada.${RESET}"
            else
                echo -e "${VERMELHO}Falha ao validar a configuração do Netplan.${RESET}"
            fi
        else
            echo -e "${AMARELO}netplan não instalado.${RESET}"
        fi
    else
        echo -e "${AMARELO}Diretório /etc/netplan não encontrado.${RESET}"
    fi
    pausa
}

# =============================================================================
# NOVAS FUNÇÕES — MÓDULO 4 (continuação)
# =============================================================================

diagnosticar_wifi() {
    echo
    echo -e "${CIANO}Diagnóstico Wi-Fi:${RESET}"
    if comando_existe nmcli; then
        echo -e "${NEGRITO}Redes disponíveis:${RESET}"
        nmcli dev wifi list 2>/dev/null | head -20
        echo
        echo -e "${NEGRITO}Interface Wi-Fi ativa:${RESET}"
        nmcli device status 2>/dev/null | grep -i wifi || echo -e "${AMARELO}Nenhuma interface Wi-Fi encontrada via nmcli.${RESET}"
    else
        echo -e "${AMARELO}nmcli não disponível.${RESET}"
    fi
    if comando_existe iwconfig; then
        echo
        echo -e "${NEGRITO}iwconfig:${RESET}"
        iwconfig 2>/dev/null
    fi
    echo
    echo -e "${NEGRITO}Qualidade do sinal (se disponível):${RESET}"
    cat /proc/net/wireless 2>/dev/null || echo -e "${AMARELO}Arquivo /proc/net/wireless não encontrado.${RESET}"
    pausa
}

reiniciar_servico_ssh() {
    systemctl restart sshd 2>/dev/null || systemctl restart ssh
}

status_ssh() {
    echo
    echo -e "${CIANO}Status do SSH:${RESET}"
    if systemctl is-active ssh &>/dev/null || systemctl is-active sshd &>/dev/null; then
        echo -e "${VERDE}✅ SSH ativo${RESET}"
    else
        echo -e "${VERMELHO}❌ SSH inativo${RESET}"
    fi
    echo
    echo -e "${NEGRITO}Detalhes:${RESET}"
    local unidade_ssh=""
    if systemctl cat ssh >/dev/null 2>&1; then
        unidade_ssh="ssh"
    elif systemctl cat sshd >/dev/null 2>&1; then
        unidade_ssh="sshd"
    fi
    if [[ -n "$unidade_ssh" ]]; then
        systemctl status "$unidade_ssh" --no-pager 2>/dev/null | head -10 || true
    else
        log_warn "Nenhuma unit ssh/sshd encontrada."
    fi
    echo
    echo -e "${NEGRITO}Porta configurada:${RESET}"
    grep -i '^Port\b' /etc/ssh/sshd_config 2>/dev/null || echo -e "${AMARELO}Porta padrão 22 (não configurada explicitamente).${RESET}"
    echo
    echo -e "${NEGRITO}Permitir root login:${RESET}"
    grep -i '^PermitRootLogin' /etc/ssh/sshd_config 2>/dev/null || echo -e "${AMARELO}Não configurado explicitamente.${RESET}"
    if confirmar_acao "Reiniciar o serviço SSH?"; then
        executar_comando "Reiniciar SSH" reiniciar_servico_ssh
    fi
    pausa
}

testar_velocidade() {
    echo
    echo -e "${CIANO}Testando velocidade de internet...${RESET}"
    log_info "Iniciando teste de velocidade."
    if comando_existe curl; then
        echo -e "${AMARELO}Medindo o download por até 15 segundos; o cálculo usa os bytes realmente recebidos.${RESET}"
        local resultado curl_status bytes tempo http_code velocidade
        resultado=$(curl --silent --show-error --location --fail --output /dev/null --max-time 15 \
            --write-out '%{size_download} %{time_total} %{http_code}' \
            https://speedtest.tele2.net/100MB.zip 2>/dev/null)
        curl_status=$?
        read -r bytes tempo http_code <<< "$resultado"
        if [[ "$bytes" =~ ^[0-9]+([.][0-9]+)?$ && "$tempo" =~ ^[0-9]+([.][0-9]+)?$ ]] &&
            awk -v t="$tempo" 'BEGIN { exit !(t > 0) }'; then
            velocidade=$(awk -v b="$bytes" -v t="$tempo" 'BEGIN { printf "%.2f", b * 8 / t / 1000000 }')
            echo -e "${VERDE}Velocidade estimada: ${velocidade} Mbps (HTTP ${http_code})${RESET}"
            if [[ "$curl_status" -ne 0 ]]; then
                echo -e "${AMARELO}Medição parcial ou incompleta (curl saiu com código $curl_status).${RESET}"
            fi
            log_info "Teste de velocidade: ${velocidade} Mbps, ${bytes} bytes em ${tempo} s."
        else
            echo -e "${AMARELO}Não foi possível medir a velocidade. Verifique a conexão e o endpoint de teste.${RESET}"
        fi
    else
        echo -e "${AMARELO}curl não instalado. Use o módulo 11 para instalar ferramentas.${RESET}"
    fi
    pausa
}

# =============================================================================
# MÓDULO 5: DIAGNÓSTICO DE DISCO E ARMAZENAMENTO
# =============================================================================

menu_disco() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│             DIAGNÓSTICO DE DISCO E ARMAZENAMENTO            │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. df -h (espaço em disco)                              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. lsblk (dispositivos de bloco)                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. blkid (UUIDs dos dispositivos)                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. mount (pontos de montagem)                           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Verificar inodes (df -ih)                            ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Maiores diretórios em /, /var, /home                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Status SMART dos discos                              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Verificar TRIM (SSD)                                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Verificar erros de disco no journalctl               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  10. Dispositivos USB (lsusb)                             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  11. Dispositivos PCI (lspci)                             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  12. Informações da BIOS/DMI (dmidecode)                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  13. Temperatura da CPU/GPU (sensors)                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-13]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) comando_disco "df -h" df -h ;;
            2) comando_disco "lsblk" lsblk ;;
            3) comando_disco "blkid" blkid ;;
            4) comando_disco "mount" mount ;;
            5) comando_disco "df -ih" df -ih ;;
            6) maiores_diretorios_raiz ;;
            7) status_smart ;;
            8) verificar_trim ;;
            9) erros_disco_journal ;;
            10) info_usb ;;
            11) info_pci ;;
            12) info_dmi ;;
            13) temperatura_sistema ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

comando_disco() {
    local desc="$1"
    shift
    local cmd
    printf -v cmd '%q ' "$@"
    echo
    echo -e "${CIANO}${desc}:${RESET}"
    "$@" 2>/dev/null || echo -e "${VERMELHO}Comando falhou.${RESET}"
    pausa
}

maiores_diretorios_raiz() {
    echo
    echo -e "${CIANO}Maiores diretórios em /:${RESET}"
    du -sh /* 2>/dev/null | sort -rh | head -15
    echo
    echo -e "${CIANO}Maiores diretórios em /var:${RESET}"
    du -sh /var/* 2>/dev/null | sort -rh | head -10
    echo
    if [[ -d /home ]]; then
        echo -e "${CIANO}Maiores diretórios em /home:${RESET}"
        du -sh /home/* 2>/dev/null | sort -rh | head -10
    fi
    pausa
}

status_smart() {
    echo
    if comando_existe smartctl; then
        local discos
        discos=$(lsblk -ndo NAME,TYPE | grep disk | awk '{print "/dev/"$1}')
        if [[ -z "$discos" ]]; then
            echo -e "${AMARELO}Nenhum disco encontrado.${RESET}"
        else
            for disco in $discos; do
                echo -e "${CIANO}SMART para $disco:${RESET}"
                smartctl -H "$disco" 2>/dev/null | grep -E 'SMART overall-health|SMART Health Status'
                echo
            done
        fi
    else
        assegurar_ferramenta "smartmontools" "smartmontools" "status_smart"
        local rc=$?
        [[ $rc -eq 2 ]] && return 0
    fi
    pausa
}

verificar_trim() {
    echo
    if comando_existe systemctl; then
        echo -e "${CIANO}Status do timer fstrim:${RESET}"
        systemctl status fstrim.timer 2>/dev/null | head -15
        echo
        if confirmar_acao "Executar fstrim -av agora?"; then
            executar_comando "Executar TRIM" fstrim -av
        fi
    else
        echo -e "${AMARELO}systemctl não disponível.${RESET}"
    fi
    pausa
}

erros_disco_journal() {
    echo
    echo -e "${CIANO}Erros de disco no journalctl (últimas 50 linhas):${RESET}"
    journalctl -p err -b 2>/dev/null | grep -iE 'disk|ata|scsi|i/o error|mount|fs' | tail -50 || echo -e "${VERDE}Nenhum erro de disco encontrado.${RESET}"
    pausa
}

# =============================================================================
# NOVAS FUNÇÕES — MÓDULO 5 (continuação)
# =============================================================================

info_usb() {
    echo
    if comando_existe lsusb; then
        echo -e "${CIANO}Dispositivos USB:${RESET}"
        lsusb 2>/dev/null
    else
        assegurar_ferramenta "lsusb (usbutils)" "usbutils" "info_usb"
        local rc=$?
        [[ $rc -eq 2 ]] && return 0
    fi
    pausa
}

info_pci() {
    echo
    if comando_existe lspci; then
        echo -e "${CIANO}Dispositivos PCI:${RESET}"
        lspci 2>/dev/null
    else
        assegurar_ferramenta "lspci (pciutils)" "pciutils" "info_pci"
        local rc=$?
        [[ $rc -eq 2 ]] && return 0
    fi
    pausa
}

info_dmi() {
    echo
    if comando_existe dmidecode; then
        echo -e "${CIANO}Informações da BIOS/Sistema (dmidecode):${RESET}"
        dmidecode -t system 2>/dev/null | grep -E 'Manufacturer|Product|Version|Serial|UUID' || echo -e "${AMARELO}Informações DMI não disponíveis.${RESET}"
        echo
        dmidecode -t bios 2>/dev/null | grep -E 'Vendor|Version|Release' || true
    else
        assegurar_ferramenta "dmidecode" "dmidecode" "info_dmi"
        local rc=$?
        [[ $rc -eq 2 ]] && return 0
    fi
    pausa
}

temperatura_sistema() {
    echo
    if comando_existe sensors; then
        echo -e "${CIANO}Temperatura do sistema (sensors):${RESET}"
        sensors 2>/dev/null
    else
        assegurar_ferramenta "lm-sensors" "lm-sensors" "temperatura_sistema"
        local rc=$?
        [[ $rc -eq 2 ]] && return 0
        echo
        if [[ -f /sys/class/thermal/thermal_zone0/temp ]]; then
            echo -e "${CIANO}Temperatura via sysfs:${RESET}"
            for zona in /sys/class/thermal/thermal_zone*/temp; do
                local temp_zona
                temp_zona=$(cat "$zona" 2>/dev/null)
                local tipo
                tipo=$(cat "${zona%/temp}/type" 2>/dev/null)
                if [[ -n "$temp_zona" ]]; then
                    echo "  $tipo: $(awk -v t="$temp_zona" 'BEGIN { printf "%.1f", t / 1000 }')°C"
                fi
            done
        fi
    fi
    pausa
}

# =============================================================================
# MÓDULO 6: DIAGNÓSTICO DE MEMÓRIA, CPU E PROCESSOS
# =============================================================================

menu_cpu_memoria() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│          DIAGNÓSTICO DE MEMÓRIA, CPU E PROCESSOS            │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. free -h (memória RAM / swap)                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. uptime (tempo de atividade e carga)                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. lscpu (informações da CPU)                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Top 10 processos por uso de memória                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Top 10 processos por uso de CPU                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Verificar swap e vmstat                              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Mostrar processos zumbis                             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Verificar carga do sistema (alerta)                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Executar htop (se instalado)                         ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  10. Matar processo por nome                              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  11. Informações da bateria (notebook)                   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  12. Verificar I/O wait e desempenho                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-12]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) exibir_cpu_mem free -h ;;
            2) exibir_cpu_mem uptime ;;
            3) exibir_cpu_mem lscpu ;;
            4) top_memoria ;;
            5) top_cpu ;;
            6) verificar_swap ;;
            7) processos_zumbis ;;
            8) alerta_carga ;;
            9) executar_htop ;;
            10) matar_processo ;;
            11) info_bateria ;;
            12) verificar_iowait ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

exibir_cpu_mem() {
    local cmd
    printf -v cmd '%q ' "$@"
    echo
    echo -e "${CIANO}Comando: $cmd${RESET}"
    "$@" 2>/dev/null || echo -e "${VERMELHO}Comando falhou.${RESET}"
    pausa
}

top_memoria() {
    echo
    echo -e "${CIANO}Top 10 processos por uso de memória:${RESET}"
    ps aux --sort=-%mem 2>/dev/null | head -11
    pausa
}

top_cpu() {
    echo
    echo -e "${CIANO}Top 10 processos por uso de CPU:${RESET}"
    ps aux --sort=-%cpu 2>/dev/null | head -11
    pausa
}

verificar_swap() {
    echo
    echo -e "${CIANO}Swap:${RESET}"
    swapon --show 2>/dev/null || echo -e "${AMARELO}Nenhuma swap ativa.${RESET}"
    echo
    echo -e "${CIANO}Uso de swap (free -h):${RESET}"
    free -h
    echo
    if comando_existe vmstat; then
        echo -e "${CIANO}vmstat:${RESET}"
        vmstat 1 3 2>/dev/null
    fi
    pausa
}

processos_zumbis() {
    echo
    local zumbis
    zumbis=$(ps aux | awk '$8 ~ /^Z/ {print}')
    if [[ -n "$zumbis" ]]; then
        echo -e "${AMARELO}Processos zumbis encontrados:${RESET}"
        echo "$zumbis"
        log_warn "Processos zumbis detectados."
    else
        echo -e "${VERDE}Nenhum processo zumbi encontrado.${RESET}"
    fi
    pausa
}

alerta_carga() {
    echo
    local load
    load=$(uptime | tr ',' '.' | awk -F'load average:' '{print $2}' | awk '{print $1}')
    local cores
    cores=$(nproc 2>/dev/null)
    if [[ -n "$cores" && "$cores" -gt 0 ]]; then
        echo -e "${CIANO}Carga atual: $load (núcleos: $cores)${RESET}"
        if awk -v l="$load" -v c="$cores" 'BEGIN { exit !(l > c) }'; then
            echo -e "${VERMELHO}⚠  CARGA ALTA: A carga ($load) excede o número de núcleos ($cores).${RESET}"
            log_warn "Carga alta detectada: $load (núcleos: $cores)"
        else
            echo -e "${VERDE}Carga normal.${RESET}"
        fi
    else
        uptime
    fi
    pausa
}

executar_htop() {
    if comando_existe htop; then
        echo -e "${CIANO}Iniciando htop (pressione q para sair)...${RESET}"
        sleep 1
        htop
    else
        echo -e "${AMARELO}htop não instalado. Use o módulo 11 para instalar.${RESET}"
    fi
    pausa
}

# =============================================================================
# NOVAS FUNÇÕES — MÓDULO 6 (continuação)
# =============================================================================

matar_processo() {
    echo
    echo -ne "${CIANO}Digite o nome do processo que deseja encerrar:${RESET} "
    read -r nome_processo
    if [[ -n "$nome_processo" ]]; then
        if [[ "$nome_processo" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
            case "${nome_processo,,}" in
                systemd*|init|bash|sh|ssh*|networkmanager|dbus*|apt*|dpkg*|unattended-upgrade|packagekit*|sudo|systemctl|login|kthreadd)
                    echo -e "${VERMELHO}O encerramento deste processo foi bloqueado por segurança.${RESET}"
                    pausa
                    return
                    ;;
            esac
            local processos
            processos=$(pgrep -x -l -- "$nome_processo" 2>/dev/null || true)
            if [[ -z "$processos" ]]; then
                echo -e "${AMARELO}Nenhum processo com esse nome exato foi encontrado.${RESET}"
                pausa
                return
            fi
            echo -e "${CIANO}Processos encontrados com o nome '$nome_processo':${RESET}"
            echo "$processos" | head -20
            echo
            if confirmar_acao "Encerrar todos os processos com o nome exato '$nome_processo'?"; then
                if confirmar_texto "$nome_processo" "Digite exatamente '$nome_processo' para confirmar:"; then
                    executar_comando "Encerrar processos $nome_processo" pkill -x -- "$nome_processo"
                fi
            fi
        else
            echo -e "${VERMELHO}Nome de processo inválido. Use apenas letras, números, pontos, traços e sublinhados.${RESET}"
        fi
    fi
    pausa
}

info_bateria() {
    echo
    if comando_existe upower; then
        local bateria
        bateria=$(upower -e 2>/dev/null | grep -i bat)
        if [[ -n "$bateria" ]]; then
            echo -e "${CIANO}Informações da bateria:${RESET}"
            for b in $bateria; do
                upower -i "$b" 2>/dev/null | grep -E 'percentage|state|time to empty|time to full|capacity|model|serial'
            done
        else
            echo -e "${AMARELO}Nenhuma bateria detectada. Pode ser um desktop.${RESET}"
        fi
    elif comando_existe acpi; then
        echo -e "${CIANO}Informações da bateria (acpi):${RESET}"
        acpi -V 2>/dev/null
    else
        assegurar_ferramenta "acpi" "acpi" "info_bateria"
        local rc=$?
        [[ $rc -eq 2 ]] && return 0
        if [[ -d /sys/class/power_supply ]]; then
            echo -e "${CIANO}Informações via sysfs:${RESET}"
            for bat in /sys/class/power_supply/BAT*/; do
                echo "Modelo: $(cat "${bat}model_name" 2>/dev/null)"
                echo "Status: $(cat "${bat}status" 2>/dev/null)"
                echo "Capacidade: $(cat "${bat}capacity" 2>/dev/null)%"
                echo
            done
        fi
    fi
    pausa
}

verificar_iowait() {
    echo
    echo -e "${CIANO}I/O Wait e desempenho do sistema:${RESET}"
    if comando_existe iostat; then
        echo -e "${NEGRITO}I/O stats por disco:${RESET}"
        iostat -x 1 3 2>/dev/null | tail -20
    else
        assegurar_ferramenta "iostat (sysstat)" "sysstat" "verificar_iowait"
        local rc=$?
        [[ $rc -eq 2 ]] && return 0
    fi
    echo
    echo -e "${NEGRITO}I/O wait (amostra de 1 segundo):${RESET}"
    local total_antes iowait_antes total_depois iowait_depois delta_total delta_iowait
    read -r total_antes iowait_antes < <(awk '/^cpu / { total=0; for (i=2; i<=9 && i<=NF; i++) total += $i; print total, $6 }' /proc/stat)
    sleep 1
    read -r total_depois iowait_depois < <(awk '/^cpu / { total=0; for (i=2; i<=9 && i<=NF; i++) total += $i; print total, $6 }' /proc/stat)
    if [[ "$total_antes" =~ ^[0-9]+$ && "$iowait_antes" =~ ^[0-9]+$ &&
        "$total_depois" =~ ^[0-9]+$ && "$iowait_depois" =~ ^[0-9]+$ ]]; then
        delta_total=$((total_depois - total_antes))
        delta_iowait=$((iowait_depois - iowait_antes))
        if ((delta_total > 0 && delta_iowait >= 0)); then
            awk -v total="$delta_total" -v wait="$delta_iowait" 'BEGIN { printf "I/O wait: %.2f%%\n", wait * 100 / total }'
        else
            echo -e "${AMARELO}Amostra insuficiente para calcular o percentual.${RESET}"
        fi
    else
        echo -e "${AMARELO}Contadores de CPU indisponíveis.${RESET}"
    fi
    echo
    echo -e "${NEGRITO}Swappiness atual:${RESET}"
    cat /proc/sys/vm/swappiness 2>/dev/null || echo -e "${AMARELO}Não disponível.${RESET}"
    echo
    echo -e "${NEGRITO}Dica de performance:${RESET}"
    local swappiness
    swappiness=$(cat /proc/sys/vm/swappiness 2>/dev/null)
    if [[ -n "$swappiness" && "$swappiness" -gt 30 ]]; then
        echo -e "${AMARELO}Swappiness está em $swappiness. Para SSDs, valores entre 10-30 são recomendados.${RESET}"
    fi
    pausa
}

# =============================================================================
# MÓDULO 7: LOGS E ERROS DO SISTEMA
# =============================================================================

menu_logs() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│                 LOGS E ERROS DO SISTEMA                    │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Erros do boot atual (journalctl -p err)              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Avisos do boot atual (journalctl -p warning)         ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Mensagens do kernel (dmesg -T)                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Logs do apt (history.log / term.log)                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Logs de autenticação (auth.log)                      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Serviços com falha (systemctl --failed)              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Exportar logs principais para arquivo                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Buscar palavra-chave nos logs                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-8]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) journal_erros ;;
            2) journal_avisos ;;
            3) dmesg_tail ;;
            4) logs_apt ;;
            5) logs_auth ;;
            6) servicos_falhos_log ;;
            7) exportar_logs ;;
            8) buscar_logs ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

journal_erros() {
    echo
    echo -e "${CIANO}Erros do boot atual (últimas 50 linhas):${RESET}"
    journalctl -p err -b 2>/dev/null --no-pager | tail -50
    pausa
}

journal_avisos() {
    echo
    echo -e "${CIANO}Avisos do boot atual (últimas 50 linhas):${RESET}"
    journalctl -p warning -b 2>/dev/null --no-pager | tail -50
    pausa
}

dmesg_tail() {
    echo
    echo -e "${CIANO}Mensagens do kernel (dmesg -T, últimas 30):${RESET}"
    dmesg -T 2>/dev/null | tail -30
    pausa
}

logs_apt() {
    echo
    if [[ -f /var/log/apt/history.log ]]; then
        echo -e "${CIANO}/var/log/apt/history.log (últimas 30 linhas):${RESET}"
        tail -30 /var/log/apt/history.log
    else
        echo -e "${AMARELO}Arquivo não encontrado.${RESET}"
    fi
    echo
    if [[ -f /var/log/apt/term.log ]]; then
        echo -e "${CIANO}/var/log/apt/term.log (últimas 30 linhas):${RESET}"
        tail -30 /var/log/apt/term.log
    else
        echo -e "${AMARELO}Arquivo não encontrado.${RESET}"
    fi
    pausa
}

logs_auth() {
    echo
    local auth_logs=("/var/log/auth.log" "/var/log/secure")
    local encontrado=false
    for log in "${auth_logs[@]}"; do
        if [[ -f "$log" ]]; then
            echo -e "${CIANO}$log (últimas 20 linhas):${RESET}"
            tail -20 "$log"
            encontrado=true
            echo
        fi
    done
    if [[ "$encontrado" == false ]]; then
        echo -e "${AMARELO}Nenhum log de autenticação encontrado.${RESET}"
        journalctl -u sshd -b --no-pager 2>/dev/null | tail -20 || echo -e "${AMARELO}sshd log não disponível.${RESET}"
    fi
    pausa
}

servicos_falhos_log() {
    echo
    echo -e "${CIANO}Serviços com falha:${RESET}"
    systemctl --failed 2>/dev/null
    pausa
}

exportar_logs() {
    local arquivo_export
    echo
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${AMARELO}[DRY-RUN] Seria criado um arquivo privado de exportação de logs em $REPORT_DIR.${RESET}"
        pausa
        return
    fi
    if ! confirmar_acao "Os logs podem conter dados pessoais e informações do sistema. Deseja exportá-los?"; then
        echo -e "${AMARELO}Exportação cancelada.${RESET}"
        pausa
        return
    fi
    if ! arquivo_export=$(mktemp --suffix=.tar.gz "${REPORT_DIR}/logs-sistema-${HOSTNAME}-${DATE_FILE}-XXXXXX"); then
        log_error "Não foi possível reservar um nome seguro para a exportação de logs."
        echo -e "${VERMELHO}Não foi possível preparar o arquivo de exportação.${RESET}"
        pausa
        return 1
    fi

    local temp_dir
    if ! temp_dir=$(mktemp -d); then
        rm -f -- "$arquivo_export"
        log_error "Não foi possível criar diretório temporário para exportar logs."
        echo -e "${VERMELHO}Não foi possível preparar a exportação.${RESET}"
        pausa
        return 1
    fi
    TEMP_DIRS+=("$temp_dir")
    if ! mkdir -p "$temp_dir/logs"; then
        rm -f -- "$arquivo_export"
        log_error "Não foi possível criar a estrutura temporária de logs."
        echo -e "${VERMELHO}Não foi possível preparar a exportação.${RESET}"
        rm -rf -- "$temp_dir"
        pausa
        return 1
    fi

    local exportacao_parcial=false
    if [[ -d /var/log/apt ]] && ! cp -r /var/log/apt "$temp_dir/logs/"; then
        exportacao_parcial=true
    fi
    if [[ -f /var/log/syslog ]] && ! cp /var/log/syslog "$temp_dir/logs/"; then
        exportacao_parcial=true
    fi
    if [[ -f /var/log/kern.log ]] && ! cp /var/log/kern.log "$temp_dir/logs/"; then
        exportacao_parcial=true
    fi
    if ! journalctl --since '7 days ago' > "$temp_dir/logs/journal-export.log"; then
        exportacao_parcial=true
    fi

    if tar czf "$arquivo_export" -C "$temp_dir" logs/ && chmod 600 -- "$arquivo_export"; then
        echo -e "${VERDE}Logs exportados: $arquivo_export${RESET}"
        log_info "Logs exportados para $arquivo_export"
        if [[ "$exportacao_parcial" == true ]]; then
            echo -e "${AMARELO}A exportação está incompleta; consulte os avisos do sistema.${RESET}"
            log_warn "Exportação parcial de logs: $arquivo_export"
        fi
    else
        rm -f -- "$arquivo_export"
        echo -e "${VERMELHO}Falha ao criar ou proteger o arquivo de logs.${RESET}"
        log_error "Falha ao criar ou proteger exportação de logs: $arquivo_export"
    fi

    rm -rf -- "$temp_dir"
    pausa
}

# =============================================================================
# NOVA FUNÇÃO — MÓDULO 7 (continuação)
# =============================================================================

buscar_logs() {
    echo
    echo -ne "${CIANO}Digite a palavra-chave para buscar nos logs do sistema:${RESET} "
    read -r palavra_busca
    if [[ -n "$palavra_busca" ]]; then
        echo -e "${CIANO}Buscando por '$palavra_busca' nos logs...${RESET}"
        echo
        if journalctl -b --no-pager 2>/dev/null | grep -iF -- "$palavra_busca" | tail -50; then
            log_info "Busca em logs por '$palavra_busca' concluída."
        else
            echo -e "${AMARELO}Nenhuma ocorrência encontrada para '$palavra_busca'.${RESET}"
        fi
        echo
        if confirmar_acao "Buscar também em logs antigos (journalctl --all)?"; then
            echo
            journalctl --no-pager 2>/dev/null | grep -iF -- "$palavra_busca" | tail -50 ||
                echo -e "${AMARELO}Nenhuma ocorrência encontrada.${RESET}"
        fi
    else
        echo -e "${AMARELO}Nenhuma palavra-chave informada.${RESET}"
    fi
    pausa
}

# =============================================================================
# MÓDULO 8: SERVIÇOS E INICIALIZAÇÃO
# =============================================================================

menu_servicos() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│               SERVIÇOS E INICIALIZAÇÃO                    │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Serviços com falha (systemctl --failed)              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Serviços em execução                                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Serviços habilitados na inicialização               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Consultar status de um serviço específico           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Reiniciar um serviço específico                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Habilitar/desabilitar serviço na inicialização     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Tempo de boot (systemd-analyze)                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Serviços mais lentos na inicialização               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-8]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) servicos_falhos_svc ;;
            2) servicos_rodando ;;
            3) servicos_habilitados ;;
            4) consultar_servico ;;
            5) reiniciar_servico ;;
            6) habilitar_servico ;;
            7) boot_analyze ;;
            8) boot_blame ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

servicos_falhos_svc() {
    echo
    echo -e "${CIANO}Serviços com falha:${RESET}"
    systemctl --failed 2>/dev/null
    pausa
}

servicos_rodando() {
    echo
    echo -e "${CIANO}Serviços em execução:${RESET}"
    systemctl list-units --type=service --state=running 2>/dev/null --no-pager | head -30
    pausa
}

servicos_habilitados() {
    echo
    echo -e "${CIANO}Serviços habilitados na inicialização:${RESET}"
    systemctl list-unit-files --state=enabled 2>/dev/null --no-pager | head -30
    pausa
}

consultar_servico() {
    echo -ne "${CIANO}Digite o nome do serviço:${RESET} "
    read -r servico_nome
    if [[ -n "$servico_nome" ]]; then
        if [[ "$servico_nome" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
            echo
            systemctl status "$servico_nome" 2>/dev/null | head -20
        else
            echo -e "${VERMELHO}Nome de serviço inválido. Use apenas letras, números, pontos, traços e sublinhados.${RESET}"
        fi
    fi
    pausa
}

reiniciar_servico() {
    echo -ne "${CIANO}Digite o nome do serviço para reiniciar:${RESET} "
    read -r servico_restart
    if [[ -n "$servico_restart" ]]; then
        if [[ "$servico_restart" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
            if confirmar_acao "Reiniciar o serviço '$servico_restart'?"; then
                executar_comando "Reiniciar $servico_restart" systemctl restart "$servico_restart"
            fi
        else
            echo -e "${VERMELHO}Nome de serviço inválido. Use apenas letras, números, pontos, traços e sublinhados.${RESET}"
        fi
    fi
    pausa
}

habilitar_servico() {
    echo -ne "${CIANO}Digite o nome do serviço:${RESET} "
    read -r servico_hab
    if [[ -n "$servico_hab" ]]; then
        if [[ "$servico_hab" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
            echo
            echo -e "${CIANO}1. Habilitar (iniciar na inicialização)${RESET}"
            echo -e "${CIANO}2. Desabilitar (não iniciar na inicialização)${RESET}"
            echo -ne "${CIANO}Escolha [1-2]:${RESET} "
            read -r opcao_hab
            case "$opcao_hab" in
                1)
                    if confirmar_acao "Habilitar '$servico_hab'?"; then
                        executar_comando "Habilitar $servico_hab" systemctl enable "$servico_hab"
                    fi
                    ;;
                2)
                    if servico_critico "$servico_hab"; then
                        echo -e "${VERMELHO}A desativação deste serviço está bloqueada para evitar perda de conectividade, segurança ou inicialização.${RESET}"
                    elif confirmar_acao "Desabilitar '$servico_hab'? Isso pode impedir funcionalidades ou serviços dependentes de iniciar."; then
                        if confirmar_texto "$servico_hab" "Digite exatamente '$servico_hab' para confirmar:"; then
                            executar_comando "Desabilitar $servico_hab" systemctl disable "$servico_hab"
                        fi
                    fi
                    ;;
                *) echo -e "${VERMELHO}Opção inválida.${RESET}" ;;
            esac
        else
            echo -e "${VERMELHO}Nome de serviço inválido. Use apenas letras, números, pontos, traços e sublinhados.${RESET}"
        fi
    fi
    pausa
}

servico_critico() {
    case "${1,,}" in
        systemd|systemd.service|systemd-*|ssh|ssh.*|sshd|sshd.*|network*|dbus*|display-manager*|cron*|apparmor*|ufw*|apt-daily*|packagekit*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

boot_analyze() {
    echo
    echo -e "${CIANO}Tempo de inicialização:${RESET}"
    systemd-analyze 2>/dev/null
    pausa
}

boot_blame() {
    echo
    echo -e "${CIANO}Serviços mais lentos na inicialização (top 15):${RESET}"
    systemd-analyze blame 2>/dev/null | head -15
    pausa
}

# =============================================================================
# MÓDULO 9: SEGURANÇA BÁSICA
# =============================================================================

menu_seguranca() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│                   SEGURANÇA BÁSICA                         │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Status do UFW (firewall)                           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Ativar UFW (com confirmação)                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Listar portas abertas (ss -tulpn)                   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Usuários com shell válido                           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Últimos logins (last)                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Tentativas de login falhas (lastb)                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Atualizações de segurança pendentes                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Verificar permissões críticas                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Status AppArmor (perfis de segurança)                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  10. Informações detalhadas de usuários                   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  11. Verificar integridade de pacotes (debsums)           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-11]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) ufw_status ;;
            2) ufw_ativar ;;
            3) portas_abertas ;;
            4) usuarios_shell ;;
            5) ultimos_logins ;;
            6) tentativas_falhas ;;
            7) seguranca_atualizacoes ;;
            8) permissoes_criticas ;;
            9) status_apparmor ;;
            10) usuarios_detalhado ;;
            11) verificar_integridade ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

ufw_status() {
    echo
    if comando_existe ufw; then
        ufw status verbose 2>/dev/null
    else
        echo -e "${AMARELO}UFW não instalado.${RESET}"
    fi
    pausa
}

ufw_ativar() {
    if comando_existe ufw; then
        if sessao_remota && ! ufw status 2>/dev/null | grep -q '^Status: active'; then
            echo -e "${VERMELHO}Ativação bloqueada: você está conectado por SSH e o UFW está inativo.${RESET}"
            echo -e "${AMARELO}Configure e teste uma regra para a porta SSH a partir de um console local antes de ativar o firewall.${RESET}"
            pausa
            return
        fi
        if confirmar_acao "Ativar UFW (firewall) agora?"; then
            executar_comando "Ativar UFW" ufw --force enable
        fi
    else
        echo -e "${AMARELO}UFW não instalado.${RESET}"
        if confirmar_acao "Deseja instalar UFW?"; then
            if [[ "$DRY_RUN" == true ]]; then
                executar_comando "Instalar UFW" apt install -y ufw
                echo -e "${AMARELO}Simulação: instale o UFW e execute esta opção novamente para ativá-lo.${RESET}"
            elif executar_comando "Instalar UFW" apt install -y ufw; then
                ufw_ativar
                return
            fi
        fi
    fi
    pausa
}

sessao_remota() {
    [[ -n "${SSH_CONNECTION:-}" || -n "${SSH_TTY:-}" ]] && return 0
    local host
    host=$(who -m 2>/dev/null | awk 'NF {gsub(/[()]/, "", $NF); print $NF}')
    [[ -n "$host" && "$host" != "localhost" && "$host" != :* ]]
}

portas_abertas() {
    echo
    echo -e "${CIANO}Portas abertas (escuta):${RESET}"
    ss -tulpn 2>/dev/null | head -30
    pausa
}

usuarios_shell() {
    echo
    echo -e "${CIANO}Usuários com shell válido (/bin/bash ou /bin/sh):${RESET}"
    grep -E '/bin/(ba|z)?sh$' /etc/passwd 2>/dev/null
    pausa
}

ultimos_logins() {
    echo
    last 2>/dev/null | head -20 || echo -e "${AMARELO}Comando 'last' não disponível.${RESET}"
    pausa
}

tentativas_falhas() {
    echo
    if comando_existe lastb; then
        lastb 2>/dev/null | head -20 || echo -e "${VERDE}Nenhuma tentativa falha registrada.${RESET}"
    else
        echo -e "${AMARELO}lastb não disponível.${RESET}"
        journalctl -u sshd -b 2>/dev/null | grep -i 'Failed password' | tail -10 || echo -e "${VERDE}Nenhuma falha de login SSH encontrada.${RESET}"
    fi
    pausa
}

seguranca_atualizacoes() {
    echo
    echo -e "${CIANO}Atualizações de segurança pendentes:${RESET}"
    apt list --upgradable 2>/dev/null | grep -i security || echo -e "${VERDE}Nenhuma atualização de segurança pendente.${RESET}"
    pausa
}

permissoes_criticas() {
    echo
    echo -e "${CIANO}Verificando permissões críticas...${RESET}"

    local paths=(
        "/etc/passwd:644"
        "/etc/shadow:640"
        "/etc/group:644"
        "/etc/sudoers:440"
        "/etc/ssh/sshd_config:600"
    )

    for item in "${paths[@]}"; do
        local path="${item%%:*}"
        local esperada="${item##*:}"
        if [[ -f "$path" ]]; then
            local atual
            atual=$(stat -c "%a" "$path" 2>/dev/null)
            if [[ "$atual" != "$esperada" ]]; then
                echo -e "${AMARELO}⚠ $path: permissão $atual (esperado: $esperada)${RESET}"
                log_warn "Permissão incorreta: $path ($atual, esperado $esperada)"
            else
                echo -e "${VERDE}✅ $path: $atual${RESET}"
            fi
        fi
    done
    pausa
}

# =============================================================================
# NOVAS FUNÇÕES — MÓDULO 9 (continuação)
# =============================================================================

status_apparmor() {
    echo
    if comando_existe aa-status; then
        echo -e "${CIANO}Status do AppArmor:${RESET}"
        aa-status 2>/dev/null | head -30
        echo
        echo -e "${NEGRITO}Últimas negações do AppArmor nos logs:${RESET}"
        journalctl -b --no-pager 2>/dev/null | grep -i 'apparmor.*denied' | tail -10 || echo -e "${VERDE}Nenhuma negação encontrada.${RESET}"
    elif [[ -d /sys/kernel/security/apparmor ]]; then
        echo -e "${CIANO}AppArmor está ativo (detectado via sysfs).${RESET}"
        echo -e "${NEGRITO}Perfis carregados:${RESET}"
        ls /sys/kernel/security/apparmor/profiles/ 2>/dev/null | wc -l
        echo -e "${NEGRITO}Modo atual:${RESET}"
        cat /sys/kernel/security/apparmor/enabled 2>/dev/null
    else
        echo -e "${AMARELO}AppArmor não está ativo ou não está instalado.${RESET}"
        if comando_existe apparmor_status; then
            apparmor_status 2>/dev/null | head -20
        fi
    fi
    pausa
}

usuarios_detalhado() {
    echo
    echo -e "${CIANO}Informações detalhadas de usuários:${RESET}"
    printf "%-20s %-8s %-8s %-30s %s\n" "USUÁRIO" "UID" "GID" "SHELL" "NOME COMPLETO"
    printf "%.0s-" {1..80}
    echo
    while IFS=: read -r nome _ uid gid desc shell; do
        if [[ "$uid" -ge 1000 ]] || [[ "$uid" -eq 0 ]]; then
            printf "%-20s %-8s %-8s %-30s %s\n" "$nome" "$uid" "$gid" "$shell" "${desc%%,*}"
        fi
    done < /etc/passwd 2>/dev/null
    echo
    echo -e "${NEGRITO}Usuários com login recente (last):${RESET}"
    last -w 2>/dev/null | head -10 || echo -e "${AMARELO}Comando last não disponível.${RESET}"
    echo
    echo -e "${NEGRITO}Contas bloqueadas/travadas:${RESET}"
    passwd -S -a 2>/dev/null | grep -E ' L ' | head -10 || echo -e "${VERDE}Nenhuma conta bloqueada encontrada.${RESET}"
    pausa
}

verificar_integridade() {
    echo
    if comando_existe debsums; then
        echo -e "${AMARELO}Verificando integridade de pacotes... Isso pode levar alguns minutos.${RESET}"
        echo -e "${CIANO}Verificando apenas pacotes críticos (base, apt):${RESET}"
        debsums -s base apt 2>/dev/null | head -20 || echo -e "${VERDE}Nenhuma alteração detectada em pacotes base.${RESET}"
    else
        assegurar_ferramenta "debsums" "debsums" "verificar_integridade"
        local rc=$?
        [[ $rc -eq 2 ]] && return 0
    fi
    echo
    echo -e "${NEGRITO}Verificação alternativa (pacotes recentemente modificados):${RESET}"
    dpkg --verify 2>/dev/null | head -20 || echo -e "${AMARELO}dpkg --verify não disponível.${RESET}"
    pausa
}

# =============================================================================
# MÓDULO 10: RELATÓRIO COMPLETO DO SISTEMA
# =============================================================================

gerar_relatorio() {
    local arquivo_relatorio
    echo
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${AMARELO}[DRY-RUN] O relatório não será gravado.${RESET}"
        pausa
        return
    fi
    if ! arquivo_relatorio=$(mktemp --suffix=.txt "${REPORT_DIR}/relatorio-sysnux-${HOSTNAME}-${DATE_FILE}-XXXXXX"); then
        log_error "Não foi possível reservar um arquivo privado para o relatório."
        echo -e "${VERMELHO}Não foi possível preparar o relatório.${RESET}"
        pausa
        return 1
    fi
    echo -e "${NEGRITO}${CIANO}Gerando relatório completo do sistema...${RESET}"
    log_info "Iniciando geração de relatório completo."

    if ! {
        echo "=================================================="
        echo "  RELATÓRIO DE MANUTENÇÃO DO SISTEMA"
        echo "=================================================="
        echo "Data/Hora:     $(date '+%Y-%m-%d %H:%M:%S')"
        echo "Hostname:      $HOSTNAME"
        echo "Usuário:       $USUARIO_ORIGINAL"
        echo "Script versão: $SCRIPT_VERSAO"
        echo

        echo "--- Versão do Ubuntu ---"
        if [[ -f /etc/os-release ]]; then
            grep -E '^PRETTY_NAME=' /etc/os-release | cut -d= -f2 | tr -d '"'
        fi
        echo

        echo "--- Kernel ---"
        uname -a
        echo

        echo "--- Uptime ---"
        uptime
        echo

        echo "--- Uso de Disco ---"
        df -h
        echo

        echo "--- Uso de Memória ---"
        free -h
        echo

        echo "--- Interfaces de Rede ---"
        ip addr show 2>/dev/null
        echo

        echo "--- Rotas ---"
        ip route show 2>/dev/null
        echo

        echo "--- DNS ---"
        cat /etc/resolv.conf 2>/dev/null
        echo
        if comando_existe resolvectl; then
            resolvectl status 2>/dev/null
        fi
        echo

        echo "--- Pacotes Atualizáveis ---"
        apt list --upgradable 2>/dev/null
        echo

        echo "--- Pacotes Quebrados ---"
        dpkg --audit 2>/dev/null
        echo

        echo "--- Serviços com Falha ---"
        systemctl --failed 2>/dev/null
        echo

        echo "--- Erros Recentes (journalctl -p err -b) ---"
        journalctl -p err -b --no-pager 2>/dev/null | tail -30
        echo

        echo "--- Status UFW ---"
        if comando_existe ufw; then
            ufw status 2>/dev/null
        else
            echo "UFW não instalado."
        fi
        echo

        echo "--- Portas Abertas ---"
        ss -tulpn 2>/dev/null
        echo

        echo "--- Espaço em /var/log ---"
        du -sh /var/log 2>/dev/null
        echo

        echo "--- Espaço em /var ---"
        du -sh /var 2>/dev/null
        echo

        echo "--- Temperatura CPU (se disponível) ---"
        sensors 2>/dev/null || echo "sensors não disponível."
        echo

        echo "--- Recomendações Finais ---"
        if [[ -f /var/run/reboot-required ]]; then
            echo "⚠  REINICIALIZAÇÃO NECESSÁRIA"
        fi
        local load
        load=$(uptime | tr ',' '.' | awk -F'load average:' '{print $2}' | awk '{print $1}')
        local cores
        cores=$(nproc 2>/dev/null)
        if [[ -n "$cores" && -n "$load" ]]; then
            if awk -v l="$load" -v c="$cores" 'BEGIN { exit !(l > c) }'; then
                echo "⚠  CARGA ALTA: $load (núcleos: $cores)"
            fi
        fi
        local erro_count
        erro_count=$(journalctl -p err -b --no-pager 2>/dev/null | wc -l)
        if [[ "$erro_count" -gt 50 ]]; then
            echo "⚠  Alto número de erros no boot: $erro_count"
        fi
        echo
        echo "--- Fim do Relatório ---"
        echo "Gerado em: $(date '+%Y-%m-%d %H:%M:%S')"
    } > "$arquivo_relatorio"; then
        rm -f -- "$arquivo_relatorio"
        echo -e "${VERMELHO}Erro ao gravar o relatório.${RESET}"
        log_error "Falha ao gravar relatório: $arquivo_relatorio"
        pausa
        return 1
    fi

    if chmod 600 -- "$arquivo_relatorio"; then
        echo -e "${VERDE}Relatório gerado: $arquivo_relatorio${RESET}"
        log_info "Relatório gerado: $arquivo_relatorio"
        echo
        echo -e "${CIANO}Resumo do relatório:${RESET}"
        echo -e "  - Hostname: $HOSTNAME"
        echo -e "  - Data: $DATE_NOW"
        echo -e "  - Tamanho: $(du -h "$arquivo_relatorio" | awk '{print $1}')"
    else
        rm -f -- "$arquivo_relatorio"
        echo -e "${VERMELHO}Erro ao gerar relatório.${RESET}"
        log_error "Falha ao gerar relatório."
    fi
    pausa
}

# =============================================================================
# MÓDULO 11: FERRAMENTAS EXTRAS PARA TÉCNICO
# =============================================================================

menu_ferramentas() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│               FERRAMENTAS EXTRAS PARA TÉCNICO              │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Instalar pacotes de ferramentas úteis               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Abrir ncdu (análise de disco)                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Abrir htop (monitor de processos)                   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Mostrar hardware (lshw -short)                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Mostrar resumo do sistema (inxi)                   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Backup da lista de pacotes instalados               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Backup dos repositórios (sources.list)              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Mostrar informações de CPU/memória (neofetch)       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Modo simulação (dry-run): $([ "$DRY_RUN" = true ] && echo 'ATIVADO' || echo 'DESATIVADO')  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  10. Informações do Docker (containers/images)            ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-10]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) instalar_ferramentas ;;
            2) abrir_ncdu ;;
            3) abrir_htop_ferramentas ;;
            4) hardware_info ;;
            5) inxi_sumario ;;
            6) backup_pacotes ;;
            7) backup_repositorios ;;
            8) neofetch_info ;;
            9) ativar_dry_run ;;
            10) docker_info ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

instalar_ferramentas() {
    local ferramentas=(
        curl
        wget
        net-tools
        dnsutils
        traceroute
        htop
        ncdu
        smartmontools
        lshw
        inxi
    )

    # Verifica se está em servidor (sem interface gráfica)
    local servidor=false
    if ! pkg_installed ubuntu-desktop && ! pkg_installed xorg; then
        servidor=true
    fi

    echo
    echo -e "${CIANO}Ferramentas a serem instaladas:${RESET}"
    for ferramenta in "${ferramentas[@]}"; do
        if comando_existe "$ferramenta"; then
            echo -e "  ${VERDE}✅ $ferramenta (já instalado)${RESET}"
        else
            echo -e "  ${AMARELO}⬜ $ferramenta${RESET}"
        fi
    done

    if [[ "$servidor" == false ]]; then
        if comando_existe fastfetch; then
            echo -e "  ${VERDE}✅ fastfetch (já instalado)${RESET}"
        else
            echo -e "  ${AMARELO}⬜ fastfetch${RESET}"
        fi
        if comando_existe neofetch; then
            echo -e "  ${VERDE}✅ neofetch (já instalado)${RESET}"
        else
            echo -e "  ${AMARELO}⬜ neofetch${RESET}"
        fi
    fi

    if [[ "$servidor" == true ]]; then
        echo -e "${AMARELO}Nota: servidor detectado — fastfetch/neofetch foram omitidos desta lista.${RESET}"
    fi

    echo
    if confirmar_acao "Deseja instalar as ferramentas listadas?"; then
        local falha_instalacao=false
        if ! executar_comando "Instalar ferramentas úteis" apt install -y "${ferramentas[@]}"; then
            falha_instalacao=true
        fi

        if [[ "$servidor" == false ]]; then
            if ! comando_existe fastfetch && ! comando_existe neofetch; then
                if ! executar_comando "Instalar neofetch" apt install -y neofetch; then
                    falha_instalacao=true
                fi
            fi
        fi

        if [[ "$DRY_RUN" == true ]]; then
            echo -e "${AMARELO}Simulação: nenhuma ferramenta foi instalada.${RESET}"
        elif [[ "$falha_instalacao" == true ]]; then
            echo -e "${VERMELHO}Uma ou mais instalações falharam; consulte as mensagens e o log.${RESET}"
            log_error "Uma ou mais instalações de ferramentas falharam."
        else
            echo -e "${VERDE}Ferramentas instaladas.${RESET}"
            log_info "Ferramentas úteis instaladas."
        fi
    fi
    pausa
}

abrir_ncdu() {
    if comando_existe ncdu; then
        echo -e "${CIANO}Iniciando ncdu (pressione q para sair)...${RESET}"
        sleep 1
        ncdu /
    else
        echo -e "${AMARELO}ncdu não instalado. Use a opção 1 para instalar.${RESET}"
    fi
    pausa
}

abrir_htop_ferramentas() {
    if comando_existe htop; then
        echo -e "${CIANO}Iniciando htop (pressione q para sair)...${RESET}"
        sleep 1
        htop
    else
        echo -e "${AMARELO}htop não instalado. Use a opção 1 para instalar.${RESET}"
    fi
    pausa
}

hardware_info() {
    echo
    if comando_existe lshw; then
        echo -e "${CIANO}Hardware (lshw -short):${RESET}"
        lshw -short 2>/dev/null | head -40
    else
        echo -e "${AMARELO}lshw não instalado.${RESET}"
    fi
    pausa
}

inxi_sumario() {
    echo
    if comando_existe inxi; then
        inxi -Fxz 2>/dev/null
    else
        echo -e "${AMARELO}inxi não instalado.${RESET}"
    fi
    pausa
}

backup_pacotes() {
    local arquivo_pacotes
    echo
    if confirmar_acao "Criar backup da lista de pacotes instalados?"; then
        if [[ "$DRY_RUN" == true ]]; then
            executar_comando "Backup da lista de pacotes" gravar_lista_pacotes "<arquivo privado temporário>"
            echo -e "${AMARELO}Simulação: o backup não foi criado.${RESET}"
        elif arquivo_pacotes=$(mktemp --suffix=.txt "${REPORT_DIR}/pacotes-instalados-${HOSTNAME}-${DATE_FILE}-XXXXXX"); then
            if executar_comando "Backup da lista de pacotes" gravar_lista_pacotes "$arquivo_pacotes"; then
                echo -e "${VERDE}Lista salva em: $arquivo_pacotes${RESET}"
                log_info "Backup de pacotes salvo: $arquivo_pacotes"
            else
                rm -f -- "$arquivo_pacotes"
                echo -e "${VERMELHO}Falha ao criar o backup da lista de pacotes.${RESET}"
            fi
        else
            echo -e "${VERMELHO}Falha ao criar o backup da lista de pacotes.${RESET}"
            log_error "Não foi possível reservar um arquivo privado para o backup de pacotes."
        fi
    fi
    pausa
}

backup_repositorios() {
    local arquivo_repos
    echo
    if confirmar_acao "Criar backup dos repositórios (/etc/apt)?"; then
        if [[ "$DRY_RUN" == true ]]; then
            executar_comando "Backup dos repositórios" gerar_backup_repositorios "<arquivo privado temporário>"
            echo -e "${AMARELO}Simulação: o backup não foi criado.${RESET}"
        elif arquivo_repos=$(mktemp --suffix=.tar.gz "${REPORT_DIR}/repositorios-backup-${HOSTNAME}-${DATE_FILE}-XXXXXX"); then
            if executar_comando "Backup dos repositórios" gerar_backup_repositorios "$arquivo_repos"; then
                echo -e "${VERDE}Backup salvo em: $arquivo_repos${RESET}"
                log_info "Backup de repositórios salvo: $arquivo_repos"
            else
                rm -f -- "$arquivo_repos"
                echo -e "${VERMELHO}Falha ao criar o backup dos repositórios.${RESET}"
            fi
        else
            echo -e "${VERMELHO}Falha ao criar o backup dos repositórios.${RESET}"
            log_error "Não foi possível reservar um arquivo privado para o backup dos repositórios."
        fi
    fi
    pausa
}

gravar_lista_pacotes() {
    dpkg --get-selections > "$1" && chmod 600 -- "$1"
}

gerar_backup_repositorios() {
    tar -czf "$1" -C / etc/apt && chmod 600 -- "$1"
}

neofetch_info() {
    echo
    if comando_existe fastfetch; then
        fastfetch 2>/dev/null
    elif comando_existe neofetch; then
        neofetch 2>/dev/null
    else
        echo -e "${AMARELO}neofetch/fastfetch não instalado. Use a opção 1 para instalar.${RESET}"
    fi
    pausa
}

# =============================================================================
# NOVAS FUNÇÕES — MÓDULO 11 (continuação)
# =============================================================================

docker_info() {
    echo
    if comando_existe docker; then
        echo -e "${CIANO}Informações do Docker Engine:${RESET}"
        docker info 2>/dev/null | grep -E '(Server Version|Containers|Images|Storage Driver|Docker Root|Kernel Version|OS Type)' || echo -e "${AMARELO}Docker parece estar rodando mas sem informações básicas.${RESET}"
        echo
        echo -e "${NEGRITO}Containers em execução:${RESET}"
        docker ps 2>/dev/null || echo -e "${AMARELO}Nenhum container rodando ou sem permissão.${RESET}"
        echo
        echo -e "${NEGRITO}Containers parados:${RESET}"
        docker ps -a --filter status=exited 2>/dev/null | tail -10 || true
        echo
        echo -e "${NEGRITO}Imagens locais:${RESET}"
        docker images 2>/dev/null | head -10 || echo -e "${VERDE}Nenhuma imagem local.${RESET}"
        echo
        echo -e "${NEGRITO}Uso de disco do Docker:${RESET}"
        docker system df 2>/dev/null | tail -5 || true
    else
        echo -e "${AMARELO}Docker não está instalado.${RESET}"
        if confirmar_acao "Deseja instalar Docker?"; then
            executar_comando "Instalar Docker" apt install -y docker.io
            if comando_existe docker; then
                executar_comando "Ativar Docker" systemctl enable --now docker
            fi
        fi
    fi
    pausa
}

# =============================================================================
# MÓDULO 12: OTIMIZAÇÃO E PERFORMANCE
# =============================================================================

menu_otimizacao() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│              OTIMIZAÇÃO E PERFORMANCE                      │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Aplicar sysctl de performance (BBR, buffers, swap)   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Desativar Wi-Fi powersave (economia de energia)      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Instalar/configurar ZRAM + earlyoom                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Desativar zswap no GRUB (para usar ZRAM)             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Habilitar fstrim.timer (TRIM semanal SSD/NVMe)       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Habilitar amd64v3 no APT (CPUs x86-64-v3)            ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Instalar comando 'sysup' (manutenção rápida)         ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-7]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) action_apply_sysctl_performance ;;
            2) action_wifi_powersave_off ;;
            3) action_install_zram_earlyoom ;;
            4) action_disable_zswap_for_zram ;;
            5) action_enable_fstrim ;;
            6) action_enable_amd64v3 ;;
            7) action_install_sysup ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

action_apply_sysctl_performance() {
    local conf="/etc/sysctl.d/99-performance.conf"
    log_warn "Aplica tunables de rede/memória/kernel em $conf (BBR, buffers, swappiness)."
    log_warn "Valores são conservadores para desktop; revise se usar servidor/VM específica."
    if confirmar_acao "Deseja aplicar o perfil sysctl de performance?"; then
        backup_file "$conf"
        cat <<'EOF' | write_root_file "$conf"
# Rede — BBR + Fast Open
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_fastopen = 3
net.core.somaxconn = 4096

# Buffers de rede
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.ipv4.tcp_rmem = 4096 87380 16777216
net.ipv4.tcp_wmem = 4096 65536 16777216

# Kernel
kernel.sched_migration_cost_ns = 500000
kernel.numa_balancing = 0

# Segurança
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# Memória (desktop + zram/swap)
vm.swappiness = 10
vm.vfs_cache_pressure = 50
EOF
        if executar_comando "Aplicar sysctl" sysctl --system; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] sysctl não aplicado."
            else
                log_ok "Sysctl aplicado."
            fi
        else
            log_err "Falha ao aplicar sysctl; revise o arquivo $conf."
        fi
        sysctl net.ipv4.tcp_congestion_control vm.swappiness vm.vfs_cache_pressure 2>/dev/null || true
    fi
    pausa
}

action_wifi_powersave_off() {
    local conf="/etc/NetworkManager/conf.d/default-wifi-powersave-on.conf"
    log_warn "Desativa economia de energia do Wi-Fi (pode aumentar consumo de bateria)."
    if confirmar_acao "Deseja desativar Wi-Fi powersave?"; then
        backup_file "$conf"
        executar_comando "Criar diretório /etc/NetworkManager/conf.d" mkdir -p /etc/NetworkManager/conf.d
        cat <<'EOF' | write_root_file "$conf"
[connection]
wifi.powersave = 2
EOF
        if executar_comando "Reiniciar NetworkManager" systemctl restart NetworkManager; then
            log_ok "Wi-Fi powersave configurado (valor 2)."
        else
            log_err "Falha ao reiniciar o NetworkManager; o powersave pode não ter sido desativado."
        fi
    fi
    pausa
}

action_install_zram_earlyoom() {
    local conf="/etc/default/zramswap"
    log_warn "Instala ZRAM e earlyoom. Ajusta ZRAM para 25% da RAM, lz4, prioridade 100."
    if confirmar_acao "Deseja instalar/configurar ZRAM + earlyoom?"; then
        apt_install_packages zram-tools earlyoom || return 1
        backup_file "$conf"
        cat <<'EOF' | write_root_file "$conf"
ALGORITHM=lz4
PERCENT=25
PRIORITY=100
EOF
        local zram_ok=true
        executar_comando "Habilitar zramswap" systemctl enable --now zramswap || zram_ok=false
        executar_comando "Habilitar earlyoom" systemctl enable --now earlyoom || zram_ok=false
        zramctl 2>/dev/null || true
        free -h 2>/dev/null || true
        if [[ "$zram_ok" == true ]]; then
            log_ok "ZRAM/earlyoom configurados."
        else
            log_err "Falha ao habilitar zramswap e/ou earlyoom; verifique o log."
        fi
    fi
    pausa
}

action_disable_zswap_for_zram() {
    local grub="/etc/default/grub"
    log_warn "Desativa zswap no GRUB para permitir que zram receba swap diretamente."
    log_warn "Requer update-grub e reinicialização."
    if confirmar_acao "Deseja desativar zswap (zswap.enabled=0)?"; then
        [[ -f "$grub" ]] || { log_err "$grub não encontrado."; pausa; return 1; }
        backup_file "$grub"
        local grub_ok=true
        if grep -q 'zswap\.enabled=' "$grub"; then
            executar_comando "Desativar zswap no GRUB" sed -i 's/zswap\.enabled=[01]/zswap.enabled=0/g' "$grub" || grub_ok=false
        else
            executar_comando "Adicionar zswap.enabled=0 ao GRUB" sed -i 's/^\(GRUB_CMDLINE_LINUX_DEFAULT="[^"]*\)"/\1 zswap.enabled=0"/' "$grub" || grub_ok=false
        fi
        if [[ "$grub_ok" != true ]]; then
            log_err "Falha ao editar $grub; update-grub não executado."
        elif [[ "$DRY_RUN" == true ]]; then
            log_info "[DRY-RUN] Edição do GRUB não aplicada."
        else
            log_info "GRUB atualizado: $(grep GRUB_CMDLINE_LINUX_DEFAULT "$grub" | head -1)"
            if comando_existe update-grub; then
                if executar_comando "Atualizar GRUB" update-grub; then
                    log_ok "zswap desativado no GRUB. Reinicie para aplicar."
                else
                    log_err "Falha no update-grub; zswap pode não ter sido desativado."
                fi
            else
                log_err "update-grub não encontrado."
            fi
        fi
    fi
    pausa
}

action_enable_fstrim() {
    if confirmar_acao "Deseja habilitar fstrim.timer (TRIM semanal para SSD/NVMe)?"; then
        if executar_comando "Habilitar fstrim.timer" systemctl enable --now fstrim.timer; then
            if [[ "$DRY_RUN" != true ]]; then
                systemctl status fstrim.timer --no-pager -l 2>/dev/null | head -8 || true
            fi
            log_ok "fstrim.timer habilitado."
        else
            log_err "Falha ao habilitar o fstrim.timer."
        fi
    fi
    pausa
}

action_enable_amd64v3() {
    local conf="/etc/apt/apt.conf.d/99enable-amd64v3"
    log_warn "Habilita pacotes amd64v3 no APT. Ganho típico pequeno; não reversível de forma trivial após upgrade."
    log_warn "Só use em CPUs com suporte a x86-64-v3. Não mova esse SSD para CPU sem suporte."
    if confirmar_texto "EU ENTENDO" "Digite 'EU ENTENDO' para confirmar que sua CPU suporta x86-64-v3:"; then
        if ! /lib64/ld-linux-x86-64.so.2 --help 2>&1 | grep -q 'x86-64-v3 (supported'; then
            log_err "CPU não reporta suporte a x86-64-v3. Abortando para segurança."
            pausa
            return 1
        fi
        backup_file "$conf"
        printf 'APT::Architecture-Variants "amd64v3";\n' | write_root_file "$conf"
        if executar_comando "apt update após amd64v3" apt update; then
            log_ok "amd64v3 habilitado no APT."
            if confirmar_acao "Executar apt upgrade agora para migrar pacotes?"; then
                if executar_comando "apt upgrade" apt upgrade -y; then
                    log_ok "Upgrade concluído. Reinicialização recomendada."
                else
                    log_err "Falha no apt upgrade após habilitar amd64v3."
                fi
            fi
        else
            log_err "Falha ao atualizar APT após habilitar amd64v3."
        fi
    fi
    pausa
}

action_install_sysup() {
    local target="/usr/local/bin/sysup"
    log_info "Instala comando global 'sysup' (APT + Snap + Flatpak + fwupdmgr + limpeza)."
    if confirmar_acao "Deseja instalar/atualizar /usr/local/bin/sysup?"; then
        cat <<'SCRIPT' | write_root_file "$target"
#!/usr/bin/env bash
set -uo pipefail
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
need_sudo() { sudo -v || exit 1; }
need_sudo
log "APT update/upgrade..."
apt-get update
apt-get upgrade -y --with-new-pkgs -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold
apt-get autoremove -y
apt-get autoclean -y
if command -v snap >/dev/null 2>&1; then log "Snap refresh..."; snap refresh || true; fi
if command -v flatpak >/dev/null 2>&1; then log "Flatpak update..."; flatpak update -y || true; flatpak uninstall --unused -y || true; fi
if command -v fwupdmgr >/dev/null 2>&1; then log "Firmware refresh/get-updates..."; fwupdmgr refresh --force || true; fwupdmgr get-updates || true; fi
journalctl --vacuum-time=30d || true
log "sysup concluído."
SCRIPT
        local rc_escrita=$?
        if [[ $rc_escrita -ne 0 ]]; then
            log_err "Falha ao escrever $target."
        elif executar_comando "chmod 0755 $target" chmod 0755 "$target"; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] Comando não instalado: $target"
            else
                log_ok "Comando instalado: $target"
            fi
        else
            log_err "Falha no chmod de $target."
        fi
        log_warn "Firmware update automático não é forçado; execute 'sudo fwupdmgr update' com energia estável."
    fi
    pausa
}

# =============================================================================
# MÓDULO 13: INSTALAÇÃO DE APLICATIVOS
# =============================================================================

menu_apps() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│              INSTALAÇÃO DE APLICATIVOS                     │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Google Chrome (oficial .deb)                         ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Free Download Manager (oficial .deb)                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. LinuxToys (PPA oficial)                              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. VirtualBox (repo Ubuntu + Extension Pack)            ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Aplicativos Flatpak - Escritório e Mídia             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Aplicativos Flatpak - Desenvolvimento                 ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Aplicativos Flatpak - Utilitários                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Aplicativos Flatpak - Internet, Jogos e Compat.      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Ferramentas de desenvolvimento (Git, Podman, ADB)    ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  10. Ferramentas CLI modernas (ripgrep, fd, fzf, bat...)  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  11. Codecs e compactadores (restricted-extras, ffmpeg)  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  12. Mesa, Vulkan, VA-API e ferramentas gráficas          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  13. PPA Kisak Mesa (stack gráfica atualizada)            ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  14. Ferramentas de monitoramento (htop, nmon, smartctl)  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  15. Nala (frontend APT moderno)                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  16. Oh My Posh (prompt + Nerd Font)                      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-16]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) action_install_google_chrome ;;
            2) action_install_fdm ;;
            3) action_install_linuxtoys ;;
            4) action_install_virtualbox ;;
            5) menu_flatpak_office_media ;;
            6) menu_flatpak_dev ;;
            7) menu_flatpak_util ;;
            8) menu_flatpak_net_games ;;
            9) action_install_dev_tools ;;
            10) action_install_modern_cli ;;
            11) action_install_codecs_compactadores ;;
            12) action_install_mesa_base ;;
            13) action_install_kisak_mesa_ppa ;;
            14) action_install_monitoring ;;
            15) menu_nala ;;
            16) action_install_oh_my_posh ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

# --- Flatpak submenus ---

menu_flatpak_office_media() {
    local c
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│         Flatpak › Escritório e Mídia                       │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. VLC                  - Player multimídia              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. GIMP                 - Edição de imagens              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Kodi                 - Media center                   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. LibreOffice          - Suíte office                   ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. OnlyOffice           - Editor de documentos           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Master PDF Editor    - Editor PDF                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar                                                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha: ${RESET}"
        read -r c || return 0
        case "$c" in
            1) flatpak_install_app "VLC" "org.videolan.VLC" ;;
            2) flatpak_install_app "GIMP" "org.gimp.GIMP" ;;
            3) flatpak_install_app "Kodi" "tv.kodi.Kodi" ;;
            4) flatpak_install_app "LibreOffice" "org.libreoffice.LibreOffice" ;;
            5) flatpak_install_app "OnlyOffice" "org.onlyoffice.desktopeditors" ;;
            6) flatpak_install_app "Master PDF Editor" "net.code_industry.MasterPDFEditor" ;;
            0) return 0 ;;
            *) echo -e "${VERMELHO}Opção inválida${RESET}" ; pausa ;;
        esac
    done
}

menu_flatpak_dev() {
    local c
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│         Flatpak › Desenvolvimento                          │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. VS Code             - IDE/editor                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. GitHub Desktop      - Git GUI                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Podman Desktop      - Containers                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Sublime Text        - IDE/editor                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. OpenCode            - Desenvolvimento por IAs          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar                                                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha: ${RESET}"
        read -r c || return 0
        case "$c" in
            1) flatpak_install_app "VS Code" "com.visualstudio.code" ;;
            2) flatpak_install_app "GitHub Desktop" "io.github.shiftey.Desktop" ;;
            3) flatpak_install_app "Podman Desktop" "io.podman_desktop.PodmanDesktop" ;;
            4) flatpak_install_app "Sublime Text" "com.sublimehq.SublimeText" ;;
            5) flatpak_install_app "OpenCode" "ai.opencode.opencode" ;;
            0) return 0 ;;
            *) echo -e "${VERMELHO}Opção inválida${RESET}" ; pausa ;;
        esac
    done
}

menu_flatpak_util() {
    local c
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│         Flatpak › Utilitários                              │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Bitwarden           - Gerenciador de senhas            ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. Resources          - Monitor de hardware               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. PeaZip             - Compactador                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Flatseal           - Permissões Flatpak                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. Warehouse          - Gerenciador Flatpak               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Spruce             - Limpeza de cache                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Gear Lever         - Gerenciador AppImage              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. CPU-X              - Informações de hardware           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Luminance          - Controle de brilho                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar                                                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha: ${RESET}"
        read -r c || return 0
        case "$c" in
            1) flatpak_install_app "Bitwarden" "com.bitwarden.desktop" ;;
            2) flatpak_install_app "Resources" "net.nokyan.Resources" ;;
            3) flatpak_install_app "PeaZip" "io.github.peazip.PeaZip" ;;
            4) flatpak_install_app "Flatseal" "com.github.tchx84.Flatseal" ;;
            5) flatpak_install_app "Warehouse" "io.github.flattool.Warehouse" ;;
            6) flatpak_install_app "Spruce" "io.github.shonubot.Spruce" ;;
            7) flatpak_install_app "Gear Lever" "it.mijorus.gearlever" ;;
            8) flatpak_install_app "CPU-X" "io.github.thetumultuousunicornofdarkness.cpu-x" ;;
            9) flatpak_install_app "Luminance" "com.sidevesh.Luminance" ;;
            0) return 0 ;;
            *) echo -e "${VERMELHO}Opção inválida${RESET}" ; pausa ;;
        esac
    done
}

menu_flatpak_net_games() {
    local c
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│     Flatpak › Internet, Jogos e Compatibilidade            │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Spotify             - Streaming de música              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. AnyDesk             - Acesso remoto                    ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. RustDesk            - Acesso remoto                    ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. FreeRDP Client      - Cliente RDP                      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. ZapZap             - Cliente WhatsApp                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Bottles             - Compatibilidade Windows          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Protontricks        - Utilitário Proton                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. Heroic Launcher    - Launcher de jogos                ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. WineCharm           - Frontend Wine                    ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar                                                          ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha: ${RESET}"
        read -r c || return 0
        case "$c" in
            1) flatpak_install_app "Spotify" "com.spotify.Client" ;;
            2) flatpak_install_app "AnyDesk" "com.anydesk.Anydesk" ;;
            3) flatpak_install_app "RustDesk" "com.rustdesk.RustDesk" ;;
            4) flatpak_install_app "FreeRDP Client" "com.freerdp.FreeRDP" ;;
            5) flatpak_install_app "ZapZap" "com.rtosta.zapzap" ;;
            6) flatpak_install_app "Bottles" "com.usebottles.bottles" ;;
            7) flatpak_install_app "Protontricks" "com.github.Matoking.protontricks" ;;
            8) flatpak_install_app "Heroic Launcher" "com.heroicgameslauncher.hgl" ;;
            9) flatpak_install_app "WineCharm" "io.github.fastrizwaan.WineCharm" ;;
            0) return 0 ;;
            *) echo -e "${VERMELHO}Opção inválida${RESET}" ; pausa ;;
        esac
    done
}

# --- App installation actions ---

action_install_google_chrome() {
    local pkg="google-chrome-stable" arch url tmp
    arch=$(dpkg --print-architecture 2>/dev/null || echo unknown)
    [[ "$arch" == "amd64" ]] || { log_err "Chrome oficial requer amd64. Arquitetura: $arch"; pausa; return 1; }
    pkg_installed "$pkg" && { log_ok "Google Chrome já instalado."; pausa; return 0; }

    log_warn "Baixa e instala Google Chrome oficial (software de terceiros)."
    if confirmar_acao "Deseja instalar Google Chrome?"; then
        apt_install_packages ca-certificates wget gpg || return 1
        url="https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"
        if ! tmp=$(mktemp --suffix=.deb "/tmp/google-chrome-stable-XXXXXX"); then
            log_err "Não foi possível criar arquivo temporário para o download."
            pausa
            return 1
        fi
        log_info "Baixando: $url"
        if [[ "$DRY_RUN" == true ]]; then
            executar_comando "Baixar Google Chrome" wget -q -O "$tmp" "$url"
            executar_comando "Instalar Google Chrome" apt install -y "$tmp"
            log_info "[DRY-RUN] Google Chrome não foi instalado."
        elif wget -q -O "$tmp" "$url"; then
            if executar_comando "Instalar Google Chrome" apt install -y "$tmp"; then
                log_ok "Google Chrome instalado."
            else
                log_err "Falha ao instalar o Google Chrome baixado."
            fi
        else
            log_err "Falha no download."
        fi
        rm -f -- "$tmp"
    fi
    pausa
}

action_install_fdm() {
    local pkg="freedownloadmanager" url tmp
    pkg_installed "$pkg" && { log_ok "FDM já instalado."; pausa; return 0; }
    log_warn "Baixa e instala Free Download Manager oficial (software de terceiros)."
    if confirmar_acao "Deseja instalar FDM?"; then
        apt_install_packages ca-certificates wget || return 1
        url="https://files2.freedownloadmanager.org/6/latest/freedownloadmanager.deb"
        if ! tmp=$(mktemp --suffix=.deb "/tmp/freedownloadmanager-XXXXXX"); then
            log_err "Não foi possível criar arquivo temporário para o download."
            pausa
            return 1
        fi
        log_info "Baixando: $url"
        if [[ "$DRY_RUN" == true ]]; then
            executar_comando "Baixar FDM" wget -q -O "$tmp" "$url"
            executar_comando "Instalar FDM" apt install -y "$tmp"
            log_info "[DRY-RUN] FDM não foi instalado."
        elif wget -q -O "$tmp" "$url"; then
            if executar_comando "Instalar FDM" apt install -y "$tmp"; then
                log_ok "FDM instalado."
            else
                log_err "Falha ao instalar o FDM baixado."
            fi
        else
            log_err "Falha no download."
        fi
        rm -f -- "$tmp"
    fi
    pausa
}

action_install_linuxtoys() {
    local pkg="linuxtoys" ppa="ppa:psygreg/linuxtoys"
    pkg_installed "$pkg" && { log_ok "LinuxToys já instalado."; pausa; return 0; }
    log_warn "Adiciona PPA oficial do LinuxToys (auditável; evita curl|bash)."
    if confirmar_acao "Deseja instalar LinuxToys via PPA?"; then
        add_ppa_safe "$ppa" || return 1
        if executar_comando "Instalar LinuxToys" apt install -y "$pkg"; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] LinuxToys não foi instalado."
            else
                log_ok "LinuxToys instalado."
            fi
        else
            log_err "Falha ao instalar LinuxToys."
        fi
    fi
    pausa
}

action_install_virtualbox() {
    local pkgs=(virtualbox virtualbox-qt virtualbox-dkms)
    local ext_pkg="virtualbox-ext-pack"
    log_info "Instalação do VirtualBox via repositório Ubuntu (multiverse) + Extension Pack."
    log_warn "O Extension Pack possui licença PUEL/Oracle; será solicitada aceitação de EULA."
    if confirmar_acao "Deseja instalar VirtualBox e Extension Pack pelo repositório Ubuntu?"; then
        apt_install_packages software-properties-common || return 1
        executar_comando "Habilitar repositório multiverse" add-apt-repository -y multiverse || log_warn "Não foi possível habilitar multiverse automaticamente."
        executar_comando "apt update" apt update

        log_info "Instalando pré-requisitos DKMS/headers..."
        apt_install_packages build-essential dkms "linux-headers-$(uname -r)" || log_warn "Falha nos pré-requisitos DKMS/headers."

        local -a to_install=()
        local p
        for p in "${pkgs[@]}"; do
            if pkg_installed "$p"; then
                log_info "Já instalado: $p"
            elif pkg_available "$p"; then
                to_install+=("$p")
            else
                log_warn "Pacote indisponível: $p"
            fi
        done
        [[ ${#to_install[@]} -gt 0 ]] && executar_comando "Instalar VirtualBox" apt install -y "${to_install[@]}"

        if pkg_installed "$ext_pkg"; then
            log_ok "Extension Pack já instalado: $ext_pkg"
        elif pkg_available "$ext_pkg"; then
            log_warn "Extension Pack requer aceite de licença (EULA)."
            if confirmar_acao "Aceitar EULA e instalar ${ext_pkg}?"; then
                if [[ "$DRY_RUN" == true ]]; then
                    log_info "[DRY-RUN] EULA do Extension Pack não pré-selecionada."
                else
                    echo "virtualbox-ext-pack virtualbox-ext-pack/license select true" | debconf-set-selections
                    echo "virtualbox-ext-pack virtualbox-ext-pack/license seen true" | debconf-set-selections
                fi
                executar_comando "Instalar Extension Pack" apt install -y "$ext_pkg"
            else
                log_info "Extension Pack ignorado pelo usuário."
            fi
        else
            log_warn "Extension Pack não disponível no repositório atual: $ext_pkg"
        fi
        comando_existe VBoxManage && log_ok "VirtualBox: $(VBoxManage --version 2>/dev/null || true)" || log_warn "VBoxManage não encontrado após instalação."
        log_warn "Se Secure Boot estiver ativo, pode ser necessário concluir enrollment do MOK para módulos DKMS."
    fi
    pausa
}

action_install_dev_tools() {
    local pkgs=(
        "git|Controle de versão"
        "build-essential|Compiladores e ferramentas de build"
        "podman|Containers sem daemon"
        "podman-compose|Compose para Podman"
        "android-tools-adb|ADB (Android Debug Bridge) - repo Ubuntu"
        "android-tools-fastboot|Fastboot para dispositivos Android - repo Ubuntu"
    )
    echo
    echo -e "${CIANO}Ferramentas de desenvolvimento:${RESET}"
    local item pkg desc
    for item in "${pkgs[@]}"; do
        pkg="${item%%|*}"
        desc="${item#*|}"
        if pkg_installed "$pkg"; then
            echo -e "  ${VERDE}✅ $pkg${RESET} - $desc"
        elif pkg_available "$pkg"; then
            echo -e "  ${AMARELO}⬜ $pkg${RESET} - $desc"
        else
            echo -e "  ${VERMELHO}❌ $pkg${RESET} - $desc (indisponível)"
        fi
    done
    echo
    if confirmar_acao "Deseja instalar as ferramentas disponíveis?"; then
        local -a to_install=()
        for item in "${pkgs[@]}"; do
            pkg="${item%%|*}"
            if ! pkg_installed "$pkg" && pkg_available "$pkg"; then
                to_install+=("$pkg")
            fi
        done
        [[ ${#to_install[@]} -gt 0 ]] && apt_install_packages "${to_install[@]}"
    fi
    pausa
}

action_install_modern_cli() {
    local pkgs=(ripgrep fd-find fzf bat eza zoxide jq unzip)
    log_info "Instala ferramentas modernas de CLI (apt, respeita PEP 668)."
    if confirmar_acao "Deseja instalar ferramentas CLI modernas?"; then
        apt_install_available_packages "${pkgs[@]}" || return 1

        local bin_dir="$(home_do_usuario_original)/.local/bin"
        executar_comando "Criar $bin_dir" sudo -u "$USUARIO_ORIGINAL" mkdir -p -- "$bin_dir"
        if comando_existe batcat && ! comando_existe bat; then
            if executar_comando "Criar symlink bat -> batcat" sudo -u "$USUARIO_ORIGINAL" ln -sf -- "$(command -v batcat)" "$bin_dir/bat"; then
                if [[ "$DRY_RUN" == true ]]; then
                    log_info "[DRY-RUN] Symlink não criado: $bin_dir/bat"
                else
                    log_ok "Symlink criado: $bin_dir/bat -> batcat"
                fi
            fi
        fi
        if comando_existe fdfind && ! comando_existe fd; then
            if executar_comando "Criar symlink fd -> fdfind" sudo -u "$USUARIO_ORIGINAL" ln -sf -- "$(command -v fdfind)" "$bin_dir/fd"; then
                if [[ "$DRY_RUN" == true ]]; then
                    log_info "[DRY-RUN] Symlink não criado: $bin_dir/fd"
                else
                    log_ok "Symlink criado: $bin_dir/fd -> fdfind"
                fi
            fi
        fi
        if [[ "$DRY_RUN" == true ]]; then
            log_info "[DRY-RUN] Ferramentas CLI modernas não foram alteradas."
        else
            log_ok "Ferramentas CLI modernas instaladas/configuradas."
        fi
    fi
    pausa
}

action_install_codecs_compactadores() {
    local pkgs=(arj cabextract lhasa 7zip rar unrar unzip zip xz-utils unace unace-nonfree cpio zstd lz4 bzip2 gzip libavcodec-extra ffmpeg gstreamer1.0-vaapi file-roller)
    log_warn "Inclui codecs/compactadores e ubuntu-restricted-extras (pode exigir multiverse e EULA)."
    if confirmar_acao "Deseja continuar?"; then
        apt_install_packages software-properties-common || return 1
        executar_comando "Habilitar repositório multiverse" add-apt-repository -y multiverse || log_warn "Não foi possível habilitar multiverse automaticamente."

        log_warn "ubuntu-restricted-extras pode incluir ttf-mscorefonts-installer (EULA Microsoft)."
        if confirmar_acao "Aceitar automaticamente EULA do ttf-mscorefonts-installer?"; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] EULA do ttf-mscorefonts-installer não pré-selecionada."
            else
                echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" | debconf-set-selections
            fi
        else
            log_warn "EULA não pré-aceita; instalação pode requerer interação."
        fi

        apt_install_available_packages ubuntu-restricted-extras "${pkgs[@]}"
    fi
    pausa
}

action_install_mesa_base() {
    if confirmar_acao "Deseja instalar Mesa Vulkan/VA-API e ferramentas de diagnóstico?"; then
        apt_install_packages mesa-vulkan-drivers mesa-va-drivers mesa-utils vulkan-tools vainfo
    fi
    pausa
}

action_install_kisak_mesa_ppa() {
    local ppa="ppa:kisak/kisak-mesa"
    log_warn "PPA de terceiro para Mesa. Pode não suportar Ubuntu 24.04+ e pode alterar stack gráfica."
    log_warn "Recomendado: snapshot/Timeshift antes."
    if confirmar_texto "EU ENTENDO" "Digite 'EU ENTENDO' para confirmar que entende os riscos:"; then
        add_ppa_safe "$ppa" || return 1
        if confirmar_acao "Executar apt upgrade agora para aplicar pacotes do PPA?"; then
            if executar_comando "apt upgrade após PPA Kisak" apt upgrade -y; then
                log_ok "Upgrade aplicado. Reinicie para garantir carregamento correto."
            else
                log_err "Falha no apt upgrade após adicionar o PPA Kisak."
            fi
        else
            log_info "PPA adicionado; upgrade não executado."
        fi
    fi
    pausa
}

action_install_monitoring() {
    if confirmar_acao "Deseja instalar htop, nmon e smartmontools?"; then
        apt_install_packages htop nmon smartmontools
    fi
    pausa
}

menu_nala() {
    local c
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│                      Nala                                   │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Instalar Nala                                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. nala fetch (selecionar mirrors)                      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. nala update && nala upgrade -y                       ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. nala history                                         ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar                                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha: ${RESET}"
        read -r c || return 0
        case "$c" in
            1) apt_install_packages nala ;;
            2) comando_existe nala && nala fetch || log_err "Nala não instalado." ;;
            3) comando_existe nala && nala update && nala upgrade -y || log_err "Nala não instalado." ;;
            4) comando_existe nala && nala history || log_err "Nala não instalado." ;;
            0) return 0 ;;
            *) echo -e "${VERMELHO}Opção inválida${RESET}" ;;
        esac
        pausa
    done
}

action_install_oh_my_posh() {
    local omp_bin="$(home_do_usuario_original)/.local/bin/oh-my-posh"
    local themes_dir="$(home_do_usuario_original)/.poshthemes"
    local theme_file="$themes_dir/jandedobbeleer.omp.json"
    local bashrc="$(home_do_usuario_original)/.bashrc"

    log_warn "Instala Oh My Posh e Nerd Font para $USUARIO_ORIGINAL (altera ~/.bashrc)."
    if confirmar_acao "Deseja instalar Oh My Posh?"; then
        apt_install_packages curl unzip fontconfig ca-certificates || return 1
        if [[ "$DRY_RUN" == true ]]; then
            executar_comando "Criar diretórios do Oh My Posh" sudo -u "$USUARIO_ORIGINAL" mkdir -p "$(home_do_usuario_original)/.local/bin" "$themes_dir"
            executar_comando "Baixar instalador do Oh My Posh" wget -q -O "/tmp/oh-my-posh-install.sh" "https://ohmyposh.dev/install.sh"
            executar_comando "Instalar Oh My Posh" sudo -u "$USUARIO_ORIGINAL" env HOME="$(home_do_usuario_original)" bash "/tmp/oh-my-posh-install.sh" -d "$(home_do_usuario_original)/.local/bin"
            log_info "[DRY-RUN] Oh My Posh não foi instalado nem configurado."
            pausa
            return 0
        fi
        sudo -u "$USUARIO_ORIGINAL" mkdir -p "$(home_do_usuario_original)/.local/bin" "$themes_dir" || return 1

        if [[ ! -x "$omp_bin" ]]; then
            log_info "Instalando Oh My Posh no home do usuário..."
            local omp_installer
            if ! omp_installer=$(sudo -u "$USUARIO_ORIGINAL" mktemp --suffix=.sh "/tmp/oh-my-posh-install-XXXXXX"); then
                log_err "Não foi possível criar arquivo temporário do instalador."
                pausa
                return 1
            fi
            if wget -q -O "$omp_installer" "https://ohmyposh.dev/install.sh"; then
                sudo -u "$USUARIO_ORIGINAL" env HOME="$(home_do_usuario_original)" bash "$omp_installer" -d "$(home_do_usuario_original)/.local/bin" || {
                    log_err "Falha ao instalar Oh My Posh."; rm -f "$omp_installer"; pausa; return 1;
                }
                rm -f "$omp_installer"
            else
                log_err "Falha ao baixar instalador do Oh My Posh."
                pausa
                return 1
            fi
        else
            log_ok "Oh My Posh já instalado em $omp_bin"
        fi

        if [[ ! -f "$theme_file" ]]; then
            sudo -u "$USUARIO_ORIGINAL" curl -fsSL \
                "https://raw.githubusercontent.com/JanDeDobbeleer/oh-my-posh/main/themes/jandedobbeleer.omp.json" \
                -o "$theme_file" || log_warn "Não foi possível baixar tema padrão."
        fi

        sudo -u "$USUARIO_ORIGINAL" env HOME="$(home_do_usuario_original)" "$omp_bin" font install meslo >/dev/null 2>&1 || \
            log_warn "Instalação automática da fonte Meslo falhou; instale manualmente se necessário."

        touch "$bashrc"; chown "$USUARIO_ORIGINAL:$USUARIO_ORIGINAL" "$bashrc"
        local omp_block
        omp_block=$'\n# >>> oh-my-posh initialize >>>\nif [ -x "$HOME/.local/bin/oh-my-posh" ]; then\n  export PATH="$HOME/.local/bin:$PATH"\n  if [ -f "$HOME/.poshthemes/jandedobbeleer.omp.json" ]; then\n    eval "$($HOME/.local/bin/oh-my-posh init bash --config \"$HOME/.poshthemes/jandedobbeleer.omp.json\")"\n  fi\nfi\n# <<< oh-my-posh initialize <<<\n'
        if ! sudo -u "$USUARIO_ORIGINAL" grep -Fqx '# >>> oh-my-posh initialize >>>' "$bashrc"; then
            if printf '%s' "$omp_block" | sudo -u "$USUARIO_ORIGINAL" tee -a "$bashrc" >/dev/null; then
                log_ok "Bloco Oh My Posh adicionado ao ~/.bashrc."
            else
                log_err "Falha ao adicionar o bloco Oh My Posh ao ~/.bashrc."
            fi
        else
            log_info "Bloco Oh My Posh já presente no ~/.bashrc."
        fi

        log_ok "Oh My Posh instalado/configurado."
        log_warn "Reabra o terminal e selecione a Nerd Font no perfil do terminal."
    fi
    pausa
}

# =============================================================================
# MÓDULO 14: CONFIGURAÇÕES DE SISTEMA
# =============================================================================

menu_config_sistema() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│              CONFIGURAÇÕES DE SISTEMA                      │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Configurar locale (pt_BR) e fuso (America/Sao_Paulo) ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. GNOME - Desabilitar animações                         ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. GNOME - Reduzir efeitos Mutter                        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. GNOME - Restaurar padrões                             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  5. GNOME - Otimizações avançadas (privacidade, etc.)     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  6. Instalar ferramentas de extensões GNOME               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  7. Instalar tema de ícones Conflux (GitHub)              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  8. DNS Cloudflare (systemd-resolved)                     ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  9. Restaurar DNS padrão                                  ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  10. Liberar LocalSend apenas para sub-rede LAN           ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  11. Baseline de segurança (UFW + unattended-upgrades)    ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-11]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) action_configure_locale_timezone ;;
            2) action_gnome_disable_animations ;;
            3) action_gnome_reduce_mutter_effects ;;
            4) action_gnome_restore_defaults ;;
            5) action_gnome_advanced_tweaks ;;
            6) action_install_gnome_extensions_helper ;;
            7) action_install_conflux_icon_theme ;;
            8) action_configure_cloudflare_dns ;;
            9) action_restore_default_dns ;;
            10) action_firewall_localsend ;;
            11) action_security_baseline ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

action_configure_locale_timezone() {
    local target_locale="pt_BR.UTF-8"
    local target_tz="America/Sao_Paulo"

    log_info "Configuração regional: locale + fuso horário + relógio"
    if confirmar_acao "Deseja configurar ${target_locale} e ${target_tz} (NTP + hwclock)?"; then
        comando_existe localectl || { log_err "localectl não encontrado."; pausa; return 1; }
        comando_existe timedatectl || { log_err "timedatectl não encontrado."; pausa; return 1; }

        comando_existe locale-gen || apt_install_packages locales || return 1
        log_info "Gerando locale ${target_locale}..."
        executar_comando "Gerar locale $target_locale" locale-gen "$target_locale" || { log_err "Falha ao gerar locale."; pausa; return 1; }

        local current_lang
        current_lang=$(localectl show -p LANG --value 2>/dev/null || true)
        if [[ "$current_lang" == "$target_locale" ]]; then
            log_ok "LANG já é ${target_locale}."
        else
            executar_comando "Definir locale $target_locale" localectl set-locale "LANG=${target_locale}" || { log_err "Falha ao definir locale."; pausa; return 1; }
            log_ok "Locale definido: ${target_locale}."
        fi

        local current_tz ntp_active
        current_tz=$(timedatectl show -p Timezone --value 2>/dev/null || true)
        if [[ "$current_tz" == "$target_tz" ]]; then
            log_ok "Fuso horário já é ${target_tz}."
        else
            executar_comando "Definir fuso horário $target_tz" timedatectl set-timezone "$target_tz" || { log_err "Falha ao definir timezone."; pausa; return 1; }
            log_ok "Fuso horário definido: ${target_tz}."
        fi

        ntp_active=$(timedatectl show -p NTP --value 2>/dev/null || true)
        if [[ "$ntp_active" == "yes" ]]; then
            log_ok "NTP já está habilitado."
        else
            executar_comando "Habilitar NTP" timedatectl set-ntp true || { log_err "Falha ao habilitar NTP."; pausa; return 1; }
            log_ok "NTP habilitado."
        fi

        if comando_existe hwclock; then
            if executar_comando "Sincronizar relógio de hardware" hwclock --systohc; then
                if [[ "$DRY_RUN" == true ]]; then
                    log_info "[DRY-RUN] Relógio de hardware não sincronizado."
                else
                    log_ok "Relógio de hardware sincronizado."
                fi
            else
                log_warn "Falha ao sincronizar hwclock."
            fi
        else
            log_warn "Comando hwclock não encontrado; sincronização de hardware ignorada."
        fi

        log_info "Status de locale:"
        localectl status || true
        log_info "Status de data/hora:"
        timedatectl status || true
        log_warn "Pode ser necessário encerrar sessão/reiniciar para aplicar o locale completamente."
    fi
    pausa
}

action_gnome_disable_animations() {
    if confirmar_acao "Desabilitar animações do GNOME para $USUARIO_ORIGINAL?"; then
        run_as_target_user gsettings set org.gnome.desktop.interface enable-animations false || return 1
        log_ok "Animações desabilitadas."
    fi
    pausa
}

action_gnome_reduce_mutter_effects() {
    if confirmar_acao "Aplicar ajustes de Mutter para $USUARIO_ORIGINAL?"; then
        run_as_target_user gsettings set org.gnome.mutter center-new-windows false || true
        run_as_target_user gsettings set org.gnome.mutter dynamic-workspaces false || true
        run_as_target_user gsettings set org.gnome.mutter workspaces-only-on-primary false || true
        run_as_target_user gsettings set org.gnome.desktop.interface enable-animations false || true
        log_ok "Ajustes Mutter aplicados (onde suportado)."
    fi
    pausa
}

action_gnome_restore_defaults() {
    if confirmar_acao "Restaurar padrões GNOME/Mutter para $USUARIO_ORIGINAL?"; then
        run_as_target_user gsettings set org.gnome.desktop.interface enable-animations true || true
        run_as_target_user gsettings set org.gnome.mutter dynamic-workspaces true || true
        run_as_target_user gsettings set org.gnome.mutter workspaces-only-on-primary true || true
        log_ok "Padrões GNOME restaurados (onde suportado)."
    fi
    pausa
}

action_gnome_advanced_tweaks() {
    log_warn "Ajustes avançados: mascara localsearch, altera privacidade e desativa extensões Ubuntu."
    if confirmar_acao "Aplicar otimizações avançadas GNOME para $USUARIO_ORIGINAL?"; then
        run_as_target_user systemctl --user mask --now localsearch-3.service localsearch-writeback-3.service 2>/dev/null || \
            log_warn "localsearch-3 não encontrado/mascarado (pode variar por versão)."

        run_as_target_user gsettings set org.gnome.desktop.privacy remember-recent-files false || true
        run_as_target_user gsettings set org.gnome.desktop.privacy remove-old-trash-files true || true
        run_as_target_user gsettings set org.gnome.desktop.privacy remove-old-temp-files true || true
        run_as_target_user gsettings set org.gnome.mutter check-alive-timeout 15000 || true
        run_as_target_user gsettings set org.gnome.desktop.wm.preferences button-layout 'appmenu:minimize,maximize,close' || true
        run_as_target_user gnome-extensions disable tiling-assistant@ubuntu.com 2>/dev/null || true
        run_as_target_user gnome-extensions disable ding@rastersoft.com 2>/dev/null || true
        log_ok "Ajustes avançados GNOME aplicados (onde suportado)."
    fi
    pausa
}

action_install_gnome_extensions_helper() {
    log_info "Instala Extension Manager e ferramentas de suporte a extensões."
    if confirmar_acao "Deseja instalar ferramentas de extensões GNOME?"; then
        apt_install_available_packages gnome-shell-extension-manager gnome-shell-extensions chrome-gnome-shell || true
        if confirmar_acao "Instalar Extension Manager via Flatpak (com.mattjakeman.ExtensionManager)?"; then
            flatpak_install_app "Extension Manager" "com.mattjakeman.ExtensionManager" || true
        fi
        log_warn "Extensões específicas devem ser instaladas conforme compatibilidade da sua versão GNOME."
    fi
    pausa
}

action_install_conflux_icon_theme() {
    local repo="https://github.com/MoshiurRahmanAdib/Conflux-Icon-Theme.git"
    local tmp=""
    local icons_dir="$(home_do_usuario_original)/.local/share/icons"
    local theme_dir="$icons_dir/Conflux"
    local staged_dir="$icons_dir/.Conflux.install.$$"
    local backup_dir="$icons_dir/.Conflux.backup.$(date +%Y%m%d-%H%M%S)-$$-$RANDOM"

    log_warn "Baixa tema de ícones de terceiro do GitHub e instala para $USUARIO_ORIGINAL."
    if confirmar_acao "Deseja instalar Conflux Icon Theme?"; then
        apt_install_packages git ca-certificates || return 1
        if [[ "$DRY_RUN" == true ]]; then
            executar_comando "Clonar tema Conflux" sudo -u "$USUARIO_ORIGINAL" git clone --depth=1 "$repo" "/tmp/Conflux-Icon-Theme-XXXXXX"
            log_info "[DRY-RUN] Tema Conflux não foi instalado."
            pausa
            return 0
        fi
        if ! tmp=$(sudo -u "$USUARIO_ORIGINAL" mktemp -d "/tmp/Conflux-Icon-Theme-XXXXXX"); then
            log_err "Não foi possível criar diretório temporário para o tema."
            pausa
            return 1
        fi

        sudo -u "$USUARIO_ORIGINAL" git clone --depth=1 "$repo" "$tmp" || { log_err "Falha ao clonar repositório."; rm -rf -- "$tmp"; pausa; return 1; }
        sudo -u "$USUARIO_ORIGINAL" mkdir -p "$icons_dir" || { log_err "Falha ao criar $icons_dir"; rm -rf -- "$tmp"; pausa; return 1; }
        sudo -u "$USUARIO_ORIGINAL" rm -rf -- "$staged_dir"
        sudo -u "$USUARIO_ORIGINAL" cp -a -- "$tmp" "$staged_dir" || { log_err "Falha ao preparar o tema."; rm -rf -- "$tmp" "$staged_dir"; pausa; return 1; }

        if [[ -e "$theme_dir" || -L "$theme_dir" ]]; then
            sudo -u "$USUARIO_ORIGINAL" mv -- "$theme_dir" "$backup_dir" || {
                log_err "Falha ao preservar o tema existente."
                rm -rf -- "$tmp" "$staged_dir"
                pausa
                return 1
            }
        fi
        if ! sudo -u "$USUARIO_ORIGINAL" mv -- "$staged_dir" "$theme_dir"; then
            if [[ -e "$backup_dir" || -L "$backup_dir" ]]; then
                sudo -u "$USUARIO_ORIGINAL" mv -- "$backup_dir" "$theme_dir" || \
                    log_err "Não foi possível restaurar o tema anterior de $backup_dir."
            fi
            rm -rf -- "$tmp" "$staged_dir"
            log_err "Falha ao ativar o tema novo."
            pausa
            return 1
        fi
        log_info "Tema anterior preservado em $backup_dir (se havia uma instalação anterior)."

        if comando_existe gtk-update-icon-cache && [[ -f "$theme_dir/index.theme" ]]; then
            sudo -u "$USUARIO_ORIGINAL" gtk-update-icon-cache -f "$theme_dir" >/dev/null 2>&1 || true
        fi

        local icon_theme_writable
        icon_theme_writable=$(run_as_target_user gsettings writable org.gnome.desktop.interface icon-theme 2>/dev/null)
        if [[ "$icon_theme_writable" == "true" ]]; then
            run_as_target_user gsettings set org.gnome.desktop.interface icon-theme "Conflux" || \
                log_warn "Tema instalado; ative manualmente no GNOME Tweaks se necessário."
        else
            log_warn "Tema instalado em $theme_dir; ative manualmente."
        fi
        rm -rf -- "$tmp"
        log_ok "Conflux Icon Theme instalado."
    fi
    pausa
}

action_configure_cloudflare_dns() {
    local conf="/etc/systemd/resolved.conf.d/90-post-install-cloudflare.conf"
    local resolv_conf_target
    log_warn "Define Cloudflare como DNS global pelo systemd-resolved; pode afetar VPNs e DNS dividido."
    if confirmar_texto "EU ENTENDO" "Digite 'EU ENTENDO' para confirmar:"; then
        comando_existe systemctl || { log_err "systemctl não encontrado."; pausa; return 1; }
        comando_existe readlink || { log_err "readlink não encontrado."; pausa; return 1; }
        if ! systemctl is-active --quiet systemd-resolved; then
            log_err "systemd-resolved não está ativo; a configuração não será aplicada."
            pausa
            return 1
        fi
        resolv_conf_target=$(readlink -f /etc/resolv.conf) || { log_err "Não foi possível verificar /etc/resolv.conf."; pausa; return 1; }
        case "$resolv_conf_target" in
            /run/systemd/resolve/stub-resolv.conf|/run/systemd/resolve/resolv.conf) ;;
            *)
                log_err "/etc/resolv.conf não aponta para systemd-resolved; a configuração não seria efetiva."
                pausa
                return 1
                ;;
        esac
        if [[ -e "$conf" ]]; then
            log_info "A configuração do Cloudflare DNS já existe."
            pausa
            return 0
        fi

        executar_comando "Criar diretório /etc/systemd/resolved.conf.d" install -d -m 0755 /etc/systemd/resolved.conf.d || { log_err "Falha ao criar /etc/systemd/resolved.conf.d."; pausa; return 1; }
        cat <<'EOF' | write_root_file "$conf"
# Managed by sysnux.sh
[Resolve]
DNS=1.1.1.1 1.0.0.1
Domains=~.
DNSOverTLS=opportunistic
DNSSEC=yes
EOF
        if executar_comando "Reiniciar systemd-resolved" systemctl restart systemd-resolved; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] Cloudflare DNS não foi aplicado."
            else
                log_ok "Cloudflare DNS configurado."
            fi
        else
            rm -f -- "$conf"
            executar_comando "Reiniciar systemd-resolved (rollback)" systemctl restart systemd-resolved || log_err "systemd-resolved também falhou ao reiniciar."
            log_err "Falha ao ativar Cloudflare DNS; configuração revertida."
        fi
    fi
    pausa
}

action_restore_default_dns() {
    local conf="/etc/systemd/resolved.conf.d/90-post-install-cloudflare.conf"
    if confirmar_acao "Remover o drop-in Cloudflare e reiniciar systemd-resolved?"; then
        if [[ ! -e "$conf" ]]; then
            log_info "O drop-in Cloudflare não existe; nenhuma alteração necessária."
            pausa
            return 0
        fi
        executar_comando "Remover drop-in Cloudflare $conf" rm -- "$conf" || { log_err "Falha ao remover $conf."; pausa; return 1; }
        executar_comando "Reiniciar systemd-resolved" systemctl restart systemd-resolved || {
            log_err "Drop-in removido, mas systemd-resolved falhou ao reiniciar."
            pausa
            return 1
        }
        if [[ "$DRY_RUN" == true ]]; then
            log_info "[DRY-RUN] Drop-in Cloudflare não removido."
        else
            log_ok "Drop-in Cloudflare removido; systemd-resolved voltou a usar as configurações restantes."
        fi
    fi
    pausa
}

action_firewall_localsend() {
    local subnet existing_rules
    log_warn "Libera LocalSend (TCP/UDP 53317) somente a partir de uma sub-rede IPv4 informada por você."
    if confirmar_texto "EU ENTENDO" "Digite 'EU ENTENDO' para confirmar:"; then
        comando_existe python3 || { log_err "python3 não encontrado."; pausa; return 1; }
        if ! comando_existe ufw && ! comando_existe firewall-cmd; then
            log_err "Nenhum UFW/firewalld detectado. Regra não aplicada."
            pausa
            return 1
        fi
        echo -ne "${CIANO}CIDR IPv4 da sua LAN (ex.: 192.168.1.0/24): ${RESET}"
        read -r subnet
        if ! python3 -c 'import ipaddress,sys; n=ipaddress.ip_network(sys.argv[1], strict=True); sys.exit(0 if n.version == 4 else 1)' "$subnet" 2>/dev/null; then
            log_err "Sub-rede IPv4 inválida. Use o endereço de rede em formato CIDR, por exemplo 192.168.1.0/24."
            pausa
            return 1
        fi

        if comando_existe ufw; then
            local status_ufw
            status_ufw=$(ufw status | awk '/^Status:/ {print $2}') || { log_err "Não foi possível consultar o estado do UFW."; pausa; return 1; }
            existing_rules=$(ufw status numbered && ufw show added) || { log_err "Não foi possível inspecionar as regras existentes do UFW."; pausa; return 1; }
            if grep -Eiq '53317.*Anywhere|Anywhere.*53317|^ufw allow 53317([ /]|$)' <<<"$existing_rules"; then
                log_err "Há uma regra LocalSend ampla existente no UFW. Remova-a manualmente antes de criar regras restritas à LAN."
                pausa
                return 1
            fi
            executar_comando "UFW: liberar LocalSend TCP para $subnet" ufw allow from "$subnet" to any port 53317 proto tcp || { log_err "Falha ao adicionar a regra TCP do UFW."; pausa; return 1; }
            executar_comando "UFW: liberar LocalSend UDP para $subnet" ufw allow from "$subnet" to any port 53317 proto udp || { log_err "Falha ao adicionar a regra UDP do UFW."; pausa; return 1; }
            [[ "${status_ufw,,}" != "active" ]] && log_warn "UFW está inativo; as regras ficam salvas, mas só valem quando ele for ativado."
        elif comando_existe firewall-cmd; then
            local zone
            zone=$(firewall-cmd --get-default-zone) || { log_err "Não foi possível consultar a zona padrão do firewalld."; pausa; return 1; }
            existing_rules=$(firewall-cmd --zone="$zone" --list-ports && firewall-cmd --zone="$zone" --list-rich-rules) || { log_err "Não foi possível inspecionar as regras existentes do firewalld."; pausa; return 1; }
            if grep -q '53317' <<<"$existing_rules"; then
                log_err "Já existe regra para a porta 53317 no firewalld. Revise-a manualmente antes de continuar."
                pausa
                return 1
            fi
            local tcp_rule="rule family=\"ipv4\" source address=\"$subnet\" port port=\"53317\" protocol=\"tcp\" accept"
            local udp_rule="rule family=\"ipv4\" source address=\"$subnet\" port port=\"53317\" protocol=\"udp\" accept"
            executar_comando "firewalld: regra LocalSend TCP para $subnet" firewall-cmd --permanent --zone="$zone" --add-rich-rule="$tcp_rule" || { log_err "Falha ao adicionar a regra TCP do firewalld."; pausa; return 1; }
            executar_comando "firewalld: regra LocalSend UDP para $subnet" firewall-cmd --permanent --zone="$zone" --add-rich-rule="$udp_rule" || { log_err "Falha ao adicionar a regra UDP do firewalld."; pausa; return 1; }
            executar_comando "Recarregar firewalld" firewall-cmd --reload || { log_err "Falha ao recarregar firewalld."; pausa; return 1; }
        fi
        log_ok "Regras LocalSend aplicadas para $subnet."
    fi
    pausa
}

action_security_baseline() {
    log_info "Baseline de segurança: UFW + unattended-upgrades + needrestart."
    if confirmar_acao "Deseja aplicar baseline de segurança?"; then
        apt_install_packages ufw unattended-upgrades needrestart || return 1

        if comando_existe ufw; then
            local ufw_status
            ufw_status=$(ufw status 2>/dev/null | awk '/^Status:/ {print $2}' || echo unknown)
            log_info "UFW status atual: $ufw_status"
            executar_comando "UFW: negar entrada por padrão" ufw default deny incoming || true
            executar_comando "UFW: permitir saída por padrão" ufw default allow outgoing || true
            if [[ "${ufw_status,,}" != "active" ]]; then
                if sessao_remota; then
                    log_err "Ativação do UFW bloqueada: sessão remota (SSH) detectada com UFW inativo."
                    log_warn "Configure e teste a regra da porta SSH a partir de um console local antes de ativar."
                else
                    executar_comando "Ativar UFW" ufw --force enable || log_warn "Não foi possível ativar UFW."
                fi
            fi
            log_ok "UFW configurado (deny incoming / allow outgoing)."
        fi

        executar_comando "Configurar unattended-upgrades" dpkg-reconfigure -f noninteractive unattended-upgrades || true
        executar_comando "Habilitar unattended-upgrades" systemctl enable --now unattended-upgrades || log_warn "Não foi possível habilitar unattended-upgrades."

        local auto_conf="/etc/apt/apt.conf.d/20auto-upgrades"
        backup_file "$auto_conf"
        cat <<'EOF' | write_root_file "$auto_conf"
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
        log_ok "Baseline de segurança aplicada."
    fi
    pausa
}

# =============================================================================
# MÓDULO 15: HARDWARE ESPECÍFICO
# =============================================================================

menu_hardware() {
    while true; do
        cabecalho
        echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
        echo -e "${NEGRITO}│              HARDWARE ESPECÍFICO                           │${RESET}"
        echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
        echo -e "${NEGRITO}│${RESET}  1. Ryzen 5 3500U - Perfil Tuned equilibrado              ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  2. AMDGPU ppfeaturemask=0xffffffff (baixa latência)      ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  3. Adicionar usuário aos grupos video,render             ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  4. Instalar radeontop/lm-sensors e sensors-detect        ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}│${RESET}  0. Voltar ao menu principal                               ${NEGRITO}│${RESET}"
        echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
        echo
        echo -ne "${CIANO}Escolha uma opção [0-4]:${RESET} "
        read -r opcao || break

        case "$opcao" in
            1) action_amd_ryzen_3500u_tuned ;;
            2) action_amd_gpu_modprobe_low_latency ;;
            3) action_add_user_video_render ;;
            4) action_install_sensors ;;
            0) break ;;
            *) echo -e "${VERMELHO}Opção inválida.${RESET}" ; pausa ;;
        esac
    done
}

action_amd_ryzen_3500u_tuned() {
    local cpu profile_conf="/etc/tuned/amd-balanced/tuned.conf"
    cpu=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//' || true)
    log_warn "AÇÃO HARDWARE-ESPECÍFICA: Ryzen 5 3500U (Zen+)."
    log_warn "Remove power-profiles-daemon, instala tuned/tuned-ppd e aplica perfil equilibrado."
    log_warn "CPU detectada: ${cpu:-desconhecida}"
    if [[ "$cpu" != *"Ryzen 5 3500U"* ]]; then
        log_err "Ação bloqueada: este perfil só pode ser aplicado ao Ryzen 5 3500U detectado."
        pausa
        return 1
    fi
    if [[ -e "$profile_conf" ]] && ! tuned_amd_balanced_profile_matches "$profile_conf"; then
        log_err "$profile_conf não corresponde exatamente ao perfil gerenciado; não será sobrescrito."
        pausa
        return 1
    fi
    if confirmar_texto "EU ENTENDO" "Digite 'EU ENTENDO' para confirmar:"; then
        apt_install_packages tuned tuned-ppd || return 1
        executar_comando "Remover power-profiles-daemon" apt-get remove --purge -y power-profiles-daemon || log_warn "power-profiles-daemon não removido."
        executar_comando "Habilitar tuned" systemctl enable --now tuned || { log_err "Falha ao habilitar tuned."; pausa; return 1; }

        executar_comando "Criar diretório do perfil tuned" mkdir -p /etc/tuned/amd-balanced || { log_err "Falha ao criar o diretório do perfil Tuned."; pausa; return 1; }
        if ! tuned_amd_balanced_profile_matches "$profile_conf"; then
            cat <<'EOF' | write_root_file "$profile_conf"
# Managed by sysnux.sh
[main]
summary=AMD Balanced with Core Performance Boost

[cpu]
governor=schedutil
energy_performance_preference=balance_performance
boost=1
EOF
        fi
        executar_comando "Aplicar perfil tuned amd-balanced" tuned-adm profile amd-balanced || { log_err "Falha ao aplicar perfil tuned."; pausa; return 1; }
        log_ok "Perfil tuned amd-balanced aplicado."
        log_warn "Reversão: apt install power-profiles-daemon && apt remove --purge tuned tuned-ppd"
    fi
    pausa
}

tuned_amd_balanced_profile_matches() {
    local conf="$1"
    [[ -f "$conf" ]] && cmp -s "$conf" <(printf '%s\n' \
        '# Managed by sysnux.sh' \
        '[main]' \
        'summary=AMD Balanced with Core Performance Boost' \
        '' \
        '[cpu]' \
        'governor=schedutil' \
        'energy_performance_preference=balance_performance' \
        'boost=1')
}

action_amd_gpu_modprobe_low_latency() {
    local conf="/etc/modprobe.d/amdgpu.conf" line="options amdgpu ppfeaturemask=0xffffffff"
    log_warn "AÇÃO SENSÍVEL: altera parâmetro amdgpu e executa update-initramfs."
    log_warn "Pode causar instabilidade em alguns hardwares."
    if ! has_amd_gpu; then
        log_err "Ação bloqueada: nenhuma GPU AMD foi detectada."
        pausa
        return 1
    fi
    if confirmar_texto "EU ENTENDO" "Digite 'EU ENTENDO' para confirmar:"; then
        backup_file "$conf"
        if [[ -f "$conf" ]] && grep -qxF "$line" "$conf"; then
            log_info "Configuração já presente em $conf."
        else
            printf '%s\n' "$line" | write_root_file "$conf" || { log_err "Falha ao escrever $conf"; pausa; return 1; }
        fi
        executar_comando "Atualizar initramfs" update-initramfs -u || { log_err "Falha no update-initramfs."; pausa; return 1; }
        log_ok "initramfs atualizado. Reinicie o sistema."
        log_info "Rollback: restaurar backup ou remover a linha e rodar update-initramfs -u."
    fi
    pausa
}

action_add_user_video_render() {
    local target="$USUARIO_ORIGINAL"
    [[ "$target" != "root" ]] || { log_err "Usuário alvo não pode ser root."; pausa; return 1; }
    log_warn "Adiciona usuário aos grupos video,render (acesso a dispositivos GPU)."
    if confirmar_acao "Adicionar '$target' aos grupos video,render?"; then
        for g in video render; do
            if getent group "$g" >/dev/null 2>&1; then
                executar_comando "Adicionar $target ao grupo $g" usermod -a -G "$g" "$target" || { log_err "Falha ao adicionar $target ao grupo $g"; pausa; return 1; }
                log_ok "$target garantido no grupo $g."
            else
                log_warn "Grupo $g não existe; ignorado."
            fi
        done
        log_warn "É necessário encerrar sessão/reiniciar para aplicar grupos."
    fi
    pausa
}

action_install_sensors() {
    log_warn "Instala radeontop/lm-sensors e pode executar detecção de sensores."
    if confirmar_acao "Deseja instalar ferramentas de sensores?"; then
        apt_install_available_packages radeontop lm-sensors || return 1
        if confirmar_acao "Executar sensors-detect automaticamente? (pode configurar módulos)"; then
            if [[ "$DRY_RUN" == true ]]; then
                executar_comando "Detectar sensores (sensors-detect --auto)" sensors-detect --auto
                log_info "[DRY-RUN] sensors-detect não foi executado."
            elif sensors-detect --auto >/dev/null 2>&1; then
                log_ok "sensors-detect --auto executado."
            else
                log_warn "sensors-detect --auto falhou/indisponível; tentando defaults."
                yes "" | sensors-detect || log_warn "Falha no sensors-detect."
            fi
        fi
    fi
    pausa
}

# =============================================================================
# MENU PRINCIPAL
# =============================================================================

exibir_menu_principal() {
    cabecalho
    echo -e "${NEGRITO}┌─────────────────────────────────────────────────────────────┐${RESET}"
    echo -e "${NEGRITO}│                      MENU PRINCIPAL                        │${RESET}"
    echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
    echo -e "${NEGRITO}│${RESET}  1.  Atualização do sistema                              ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  2.  Limpeza do sistema                                  ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  3.  Correção de pacotes quebrados                       ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  4.  Diagnóstico de rede                                 ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  5.  Diagnóstico de disco e armazenamento                ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  6.  Diagnóstico de memória, CPU e processos             ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  7.  Logs e erros do sistema                             ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  8.  Serviços e inicialização                            ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  9.  Segurança básica                                    ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  10. Relatório completo do sistema                       ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  11. Ferramentas extras para técnico                     ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  12. Otimização e performance                            ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  13. Instalação de aplicativos                           ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  14. Configurações de sistema                            ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  15. Hardware específico                                 ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}│${RESET}  16. Sair                                                ${NEGRITO}│${RESET}"
    echo -e "${NEGRITO}├─────────────────────────────────────────────────────────────┤${RESET}"
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${NEGRITO}│${RESET}  ${AMARELO}⚡ Modo simulação ATIVADO - Nenhuma alteração de sistema será executada${RESET}  ${NEGRITO}│${RESET}"
    fi
    echo -e "${NEGRITO}└─────────────────────────────────────────────────────────────┘${RESET}"
    echo
    echo -ne "${CIANO}Escolha uma opção [1-16]:${RESET} "
}

# =============================================================================
# INÍCIO DA EXECUÇÃO
# =============================================================================

# Este script não oferece execução automática: ações de manutenção exigem revisão.
for arg in "$@"; do
    case "$arg" in
        --cron-mode)
            echo "O modo --cron-mode foi desativado por segurança. Execute o menu interativo e revise cada ação." >&2
            exit 2
            ;;
        *)
            echo "Argumento não reconhecido: $arg" >&2
            echo "Uso: sudo $0" >&2
            exit 2
            ;;
    esac
done

# Verificações iniciais
verificar_root
verificar_ubuntu

# Cria o arquivo de log se não existir
if [[ -L "$LOG_FILE" ]] || ! touch "$LOG_FILE" 2>/dev/null || ! chmod 600 -- "$LOG_FILE"; then
    echo -e "${VERMELHO}Não foi possível criar o arquivo de log: $LOG_FILE${RESET}"
    echo -e "${AMARELO}Verifique permissões e confirme que o caminho não é um link simbólico.${RESET}"
    exit 1
fi

log_info "============================================"
log_info "Script iniciado pelo usuário $USUARIO_ORIGINAL"
log_info "Hostname: $HOSTNAME"
log_info "Versão do script: $SCRIPT_VERSAO"
log_info "Modo simulação: $DRY_RUN"
log_info "============================================"

# Loop principal do menu
while true; do
    exibir_menu_principal
    read -r opcao_principal || { echo; log_info "Entrada encerrada (EOF); saindo do menu principal."; exit 0; }

    case "$opcao_principal" in
        1) menu_atualizacao ;;
        2) menu_limpeza ;;
        3) menu_correcao_pacotes ;;
        4) menu_rede ;;
        5) menu_disco ;;
        6) menu_cpu_memoria ;;
        7) menu_logs ;;
        8) menu_servicos ;;
        9) menu_seguranca ;;
        10) gerar_relatorio ;;
        11) menu_ferramentas ;;
        12) menu_otimizacao ;;
        13) menu_apps ;;
        14) menu_config_sistema ;;
        15) menu_hardware ;;
        16)
            echo
            echo -e "${CIANO}Encerrando script. Até logo!${RESET}"
            log_info "Script encerrado pelo usuário."
            exit 0
            ;;
        *)
            echo -e "${VERMELHO}Opção inválida. Digite um número entre 1 e 16.${RESET}"
            pausa
            ;;
    esac
done
