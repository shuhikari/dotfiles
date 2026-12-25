#!/bin/bash
# Arnês dos testes da fila-pesada: comandos `sleep` e medições simuladas.
# Nenhuma mensagem real: em simulação o orca só é chamado via FILA_ORCA_CMD.
# Não toca na fila real (estado e trava antiga em diretório temporário).
# Carregado por fila-pesada*.test.sh. FILA_ALVO troca o script testado.
# shellcheck disable=SC2016  # os `sh -c '...'` expandem no processo filho
# shellcheck disable=SC2086  # números de bilhete e pids do próprio teste
set -u

FILA="${FILA_ALVO:-$(cd "$(dirname "$0")/../bin" && pwd)/fila-pesada}"
RAIZ=$(mktemp -d "${TMPDIR:-/tmp}/fila-teste.XXXXXX")
FALHAS=0
TOTAL=0
unset FILA_PESADA_JOB FILA_MAX_SIMULTANEOS FILA_ORCA_CMD FILA_SAIDA_MAX_KB
unset ORCA_AGENT_SESSION_ID ORCA_TERMINAL_HANDLE ORCA_CLI_COMMAND

limpa() { # cancela o que sobrou do cenário; nenhum supervisor de teste fica vivo
  local b
  [ -n "${T:-}" ] || return 0
  for b in "$T"/estado/bilhetes/*; do
    [ -f "$b/estado" ] || continue
    case "$(cat "$b/estado")" in
      esperando|rodando|interrompido) "$FILA" cancelar "$((10#${b##*/}))" >/dev/null 2>&1 ;;
    esac
  done
  pkill -KILL -f "__supervisor [0-9]* $T/" 2>/dev/null
}
trap limpa EXIT

novo() { # zera o cenário
  limpa
  T="$RAIZ/$1"
  mkdir -p "$T/sim" "$T/estado"
  export FILA_DIR="$T/estado" FILA_SIM_DIR="$T/sim" FILA_TRAVA_ANTIGA="$T/trava-antiga"
  export FILA_POLL_SEG=0.2 FILA_AMOSTRA_SEG=0.5 FILA_ACOMPANHAR_SEG=60
  sim disponivel_mb 8000; sim pressao 1; sim ocioso_seg 0; : > "$T/sim/ps"
  echo "== $1"
}
sim() { echo "$2" > "$T/sim/$1"; }
ok() { # descrição, comando de verificação
  local d="$1"; shift
  TOTAL=$((TOTAL + 1))
  if "$@"; then echo "  ok   $d"; else echo "  FALHA $d"; FALHAS=$((FALHAS + 1)); fi
}
tem() { grep -q -- "$2" "$1"; }
nao_tem() { ! grep -q -- "$2" "$1"; }
igual() { [ "$1" = "$2" ] || { echo "       esperado '$2', veio '$1'"; return 1; }; }
morto() { ! kill -0 "$1" 2>/dev/null; }
# shellcheck disable=SC2329  # chamadas via ok/eval
esperar_arquivo() { local i=0; while [ ! -s "$1" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done; }
marcado() { # nome duração: registra início e fim no log do cenário
  echo "echo ini-$1 >> $T/log; sleep $2; echo fim-$1 >> $T/log"
}
seq_log() { tr '\n' ' ' < "$T/log" | sed 's/ $//'; }

bil() { printf '%s/estado/bilhetes/%08d' "$T" "$1"; }
ultimo() { cat "$T/estado/seq"; }
est() { cat "$(bil "$1")/estado" 2>/dev/null; }
ate() { # espera (até 60s) o comando passar
  local i=0
  until "$@" 2>/dev/null; do sleep 0.2; i=$((i + 1)); [ $i -lt 300 ] || return 1; done
}
no_estado() { [ "$(est "$1")" = "$2" ]; }
sup() { head -n 1 "$(bil "$1")/sup"; }
# submete sem acompanhar; o número fica em N
enviar() { FILA_ACOMPANHAR_SEG=0 "$FILA" "$@" >/dev/null 2>"$T/enviar"; N=$(ultimo); }
cancela() { "$FILA" cancelar "$1" >/dev/null 2>&1; }
# pedido que não pode entrar: confere o motivo e cancela. $1 = texto, resto = pedido
barrado() {
  local texto="$1" r=0; shift
  [ $# -gt 0 ] || set -- --classe leve sleep 0.1
  enviar "$@"
  ate grep -q -- "$texto" "$(bil "$N")/detalhe" || { echo "       motivo: $(cat "$(bil "$N")/motivo" 2>/dev/null) / $(est "$N")"; r=1; }
  cancela "$N"
  return $r
}
repo() { # cria um repositório git em $T/$1
  mkdir -p "$T/$1"
  git -C "$T/$1" init -q
  novo_commit "$1"
}
novo_commit() {
  git -C "$T/$1" -c user.name=teste -c user.email=teste@exemplo -c commit.gpgsign=false \
    -c core.hooksPath=/dev/null commit -q --allow-empty -m x
}


terminar() {
  limpa
  echo "== fim"
  sem_supervisor() { ! pgrep -f "__supervisor [0-9]* $RAIZ/" >/dev/null; }
  ok "nenhum supervisor de teste vivo" ate sem_supervisor
  sem_supervisor || pgrep -fl "__supervisor [0-9]* $RAIZ/" | cut -c1-250

  echo
  echo "$((TOTAL - FALHAS)) de $TOTAL verificações passaram"
  rm -rf "$RAIZ"
  [ $FALHAS -eq 0 ]
}
