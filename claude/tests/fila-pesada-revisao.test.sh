#!/bin/bash
# Um grupo de testes por ponto da revisão do commit 2dac0e5.
# FILA_ALVO=<script antigo> mostra que falham nele.
# Não toca na fila real (estado e trava antiga em diretório temporário).
# Uso: bash claude/tests/fila-pesada-revisao.test.sh
# shellcheck disable=SC2016  # os `sh -c '...'` expandem no processo filho
# shellcheck disable=SC2086  # números de bilhete e pids do próprio teste
# shellcheck source-path=SCRIPTDIR source=fila-pesada.lib.sh
. "$(dirname "$0")/fila-pesada.lib.sh"
cd "$RAIZ" || exit 1

novo p1-juncao-por-ambiente
sim disponivel_mb 100
VAR=a enviar sh -c 'printenv VAR'; um=$N
VAR=b enviar sh -c 'printenv VAR'; dois=$N
ok "VAR=a e VAR=b viram dois bilhetes" test "$um" != "$dois"
sim disponivel_mb 8000
ate no_estado $um concluido; ate no_estado $dois concluido
ok "cada um roda com o seu ambiente" igual "$(cat "$(bil $um)/saida") $(cat "$(bil $dois)/saida")" "a b"

novo p2-orfao
enviar sh -c "sleep 60 & echo \$! > $T/filho; sleep 3"
esperar_arquivo "$T/filho"; filho=$(cat "$T/filho"); lider=$(cat "$(bil 1)/pgid")
kill -9 "$(sup 1)"
ate morto $lider
"$FILA" status > "$T/st" 2>/dev/null
ok "líder saiu e há filho vivo: o bilhete segue em execução" eval "no_estado 1 rodando && tem '$T/st' 'sem supervisor'"
ok "a vaga continua ocupada" barrado "já com 1 em execução" --classe leve sleep 0.1
sim ocioso_seg 900; sim disponivel_mb 2900
mkdir -p "$T/x"; cd "$T/x" || exit 1
ok "a reserva de memória continua" barrado "reserva dos outros 1,7 GB" --classe leve sleep 0.2
cd "$RAIZ" || exit 1
sim ocioso_seg 0; sim disponivel_mb 8000
"$FILA" cancelar 1 2>/dev/null
ok "cancelar encerra o grupo" eval "sleep 0.5; morto $filho"
ok "e libera a vaga" eval "no_estado 1 cancelado && '$FILA' true 2>/dev/null"
# grupo que não é o nosso (pgid reaproveitado): membros fora da janela
enviar sh -c "sleep 60 & echo \$! > $T/filho2; sleep 3"; n=$N
esperar_arquivo "$T/filho2"; filho=$(cat "$T/filho2"); lider=$(cat "$(bil $n)/pgid")
kill -9 "$(sup $n)"; ate morto $lider; sleep 1
echo $(( $(date +%s) + 1000 )) > "$(bil $n)/inicio"; rm -f "$(bil $n)/membros"
"$FILA" cancelar $n >/dev/null 2>&1
ok "grupo com membros fora da janela não é morto" eval "sleep 0.5; kill -0 $filho"
kill $filho 2>/dev/null

novo p3-mesmo-repositorio
sim ocioso_seg 900; sim disponivel_mb 30000
repo um; repo dois; git -C "$T/um" worktree add -q "$T/um-wt" 2>/dev/null
cd "$T/um" || exit 1
enviar --classe suite sleep 30; a=$N; ate no_estado $a rodando
cd "$T/um-wt" || exit 1
ok "duas suites do mesmo repositório (outro worktree) não rodam juntas" barrado "mesmo repositório" --classe suite sleep 0.1
ok "nem leve junto de suite do mesmo repositório" barrado "mesmo repositório" --classe leve sleep 0.1
cd "$T/dois" || exit 1
"$FILA" --classe suite sleep 0.1 2>/dev/null; st=$?
ok "suite de outro repositório roda" igual $st 0
cancela $a
cd "$T/um" || exit 1
enviar --classe pesada sleep 31; a=$N; ate no_estado $a rodando
cd "$T/dois" || exit 1
ok "nunca duas pesadas, mesmo de repositórios diferentes" barrado "nunca duas juntas" --classe pesada sleep 0.1
cancela $a
cd "$T/um" || exit 1
enviar --classe leve sleep 32; a=$N; ate no_estado $a rodando
"$FILA" --classe leve sleep 0.1 2>/dev/null; st=$?
ok "duas leves do mesmo repositório rodam juntas" igual $st 0
cancela $a
cd "$RAIZ" || exit 1

novo p4-historico-por-diretorio
sim arvore_mb 2000
repo mono; mkdir -p "$T/mono/apps/a" "$T/mono/apps/b"
cd "$T/mono/apps/a" || exit 1
for _ in 1 2 3 4; do "$FILA" sleep 1 2>"$T/err"; done
ok "no mesmo app o histórico vale" tem "$T/err" "custo 2,3 GB"
cd "$T/mono/apps/b" || exit 1
"$FILA" sleep 1 2>"$T/err"
ok "em outro app do monorepo vale o custo da classe" tem "$T/err" "custo 1,7 GB"
cd "$RAIZ" || exit 1

novo p5-morto-na-espera
cat > "$T/orca" <<EOF
#!/bin/sh
echo "\$*" >> "$T/orca.log"
EOF
chmod +x "$T/orca"; export FILA_ORCA_CMD="$T/orca" ORCA_AGENT_SESSION_ID=teste-p5
sim disponivel_mb 100
enviar sleep 0.1; um=$N
enviar sleep 0.2; dois=$N
ate test -f "$(bil $dois)/motivo"; kill -9 "$(sup $dois)"
ok "outro supervisor vivo marca reenviar, sem chamada nova" ate no_estado $dois reenviar
ok "e avisa quem pediu" ate grep -q "pedido $dois" "$T/orca.log"
cancela $um; unset FILA_ORCA_CMD ORCA_AGENT_SESSION_ID
ok "o limite sem supervisor vivo está no cabeçalho" tem "$FILA" "Limite: supervisor morto na espera"

novo p6-stdout-stderr
"$FILA" sh -c 'echo SAIU; echo ERROU >&2' > "$T/out" 2>"$T/err"
ok "chamada normal: stdout só com o do comando" igual "$(cat "$T/out")" SAIU
ok "chamada normal: stderr do comando em stderr" tem "$T/err" '^ERROU$'
"$FILA" resultado 1 > "$T/out" 2>"$T/err"
ok "resultado: canais separados" eval "[ \"\$(cat '$T/out')\" = SAIU ] && tem '$T/err' '^ERROU$'"
"$FILA" aguardar 1 > "$T/out" 2>"$T/err"
ok "aguardar: canais separados" eval "[ \"\$(cat '$T/out')\" = SAIU ] && tem '$T/err' '^ERROU$'"

novo p7-segredo-em-argumento
sim disponivel_mb 100
enviar echo --token s3gr3do-xyz; um=$N
ate test -f "$(bil $um)/motivo"
ok "o comando com segredo não vai para o disco" eval "[ ! -e '$(bil $um)/cmd' ] && ! grep -rq s3gr3do '$T/estado'"
ok "nem para a linha de comando do supervisor" eval "! ps -o args= -p $(sup $um) | grep -q s3gr3do"
sim disponivel_mb 8000; ate no_estado $um concluido
ok "roda recebendo o argumento por pipe" igual "$(cat "$(bil $um)/saida")" "--token s3gr3do-xyz"
ok "sup.log não tem o segredo" nao_tem "$(bil $um)/sup.log" s3gr3do
sim disponivel_mb 100
enviar echo --token s3gr3do-abc; dois=$N
ate test -f "$(bil $dois)/motivo"; kill -9 "$(sup $dois)"
"$FILA" aguardar $dois >/dev/null 2>"$T/err"; st=$?
ok "supervisor morto: precisa reenviar (69)" eval "[ $st = 69 ] && tem '$T/err' 'envie o comando de novo'"
sim disponivel_mb 8000
"$FILA" echo --token s3gr3do-abc > "$T/out" 2>/dev/null
ok "reenviando, roda" igual "$(cat "$T/out")" "--token s3gr3do-abc"
"$FILA" sleep 0.1 2>/dev/null
ok "comando sem segredo: cmd apagado ao encerrar" test ! -e "$(bil "$(ultimo)")/cmd"

novo p8-funcoes-exportadas
# shellcheck disable=SC2329  # chamada pelo bash filho
minha_funcao() { echo da-funcao; }
export -f minha_funcao
"$FILA" /bin/bash -c minha_funcao > "$T/out" 2>/dev/null
ok "função exportada chega ao comando" igual "$(cat "$T/out")" da-funcao
unset -f minha_funcao
(unset SDKROOT CPATH LIBRARY_PATH MANPATH; "$FILA" /usr/bin/env > "$T/out" 2>/dev/null)
ok "nada do que o python da Apple acrescenta" eval "! grep -qE '^(SDKROOT|CPATH|LIBRARY_PATH|MANPATH)=' '$T/out'"

novo p9-chamada-aninhada
sim disponivel_mb 30000
# supervisor morto, comando vivo chamando a fila por dentro
enviar sh -c "echo > $T/pronto; while [ ! -e $T/vai ]; do sleep 0.2; done; FILA_ACOMPANHAR_SEG=5 $FILA echo dentro; echo > $T/fim"
esperar_arquivo "$T/pronto"; kill -9 "$(sup 1)"; : > "$T/vai"
ate test -e "$T/fim"
ok "supervisor morto: a chamada interna conclui sem ficar presa" eval "grep -qx dentro '$(bil 1)/saida' && [ \$(cat '$T/estado/seq') = 1 ]"
# o caso normal, direto e por um filho em outro grupo (vale a ancestralidade)
"$FILA" sh -c "$FILA echo direto" > "$T/out" 2>/dev/null
ok "aninhada normal roda direto" eval "grep -qx direto '$T/out' && [ \$(cat '$T/estado/seq') = 2 ]"
"$FILA" /bin/bash -c "set -m; $FILA echo neto & wait" > "$T/out" 2>/dev/null
ok "e também por um descendente que trocou de grupo" eval "grep -qx neto '$T/out' && [ \$(cat '$T/estado/seq') = 3 ]"
# variável herdada de trabalho encerrado, ou por processo fora do grupo
"$FILA" sh -c 'echo "$FILA_PESADA_JOB"' > "$T/herdada" 2>/dev/null
FILA_PESADA_JOB=$(cat "$T/herdada") "$FILA" echo fora > "$T/out" 2>/dev/null
ok "herdada de trabalho encerrado entra na fila" eval "grep -qx fora '$T/out' && [ \$(cat '$T/estado/seq') = 5 ]"
enviar sleep 20; n=$N; ate no_estado $n rodando
FILA_PESADA_JOB=$(bil $n) ; export FILA_PESADA_JOB
ok "herdada por quem está fora do grupo não fura a fila" barrado "já com 1 em execução" --classe leve sleep 0.1
unset FILA_PESADA_JOB
cancela $n

terminar
