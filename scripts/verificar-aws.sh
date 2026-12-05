#!/usr/bin/env bash
# Corre en un solo paso las pruebas de la seccion 5 de docs/pruebas.md contra la version final
# desplegada, y guarda todo en evidencias/resultados-aws.md (para pegar en pruebas.md).
#
# Uso: ./scripts/verificar-aws.sh <equipo>
#
# Hace: 1 recorrido de extremo a extremo · 2 carga · 3 limite de peticiones ·
#       6 envia un mensaje corrupto a la cola (la alarma llega al jefe ~10 min despues) ·
#       7 minimo privilegio (si la cuenta deja leer IAM).
# No hace (necesitan una persona): 4 correo al usuario · 5 alerta de SLA · 8 destruir y recrear · 9 Cost Explorer.
set -uo pipefail
cd "$(dirname "$0")/.."
EQUIPO="${1:?Uso: verificar-aws.sh <equipo>}"
STACK="gtn-${EQUIPO}"
SALIDA="evidencias/resultados-aws.md"
RESUMEN=()

salida() {
  aws cloudformation describe-stacks --stack-name "$STACK" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text
}

API=$(salida ApiUrl) || { echo "No encuentro el stack $STACK. ¿Se desplego con ./scripts/deploy.sh $EQUIPO ...?"; exit 1; }
SITIO=$(salida SitioWebUrl); COLA=$(salida ColaUrl); TABLERO=$(salida DashboardUrl)

bloque() {  # bloque <numero> <titulo> <comando...>: corre el comando y guarda su salida
  local num="$1" titulo="$2"; shift 2
  echo; echo "== $num. $titulo"
  local out; out=$("$@" 2>&1); local rc=$?
  echo "$out"
  { echo "### $num. $titulo"; echo; echo '```'; echo "\$ ${*}"; echo "$out"; echo '```'; echo; } >> "$SALIDA"
  return $rc
}

{
  echo "# Resultados en AWS · $(date '+%Y-%m-%d %H:%M')"
  echo
  echo "Generado por \`scripts/verificar-aws.sh $EQUIPO\`. Copiar el resumen a la sección 5 de [docs/pruebas.md](../docs/pruebas.md)."
  echo
  echo "| Salida del stack | Valor |"
  echo "|---|---|"
  echo "| ApiUrl | $API |"
  echo "| SitioWebUrl | $SITIO |"
  echo "| DashboardUrl | $TABLERO |"
  echo
} > "$SALIDA"

if bloque 1 "Recorrido de extremo a extremo" ./scripts/demo.sh "$API"; then
  RESUMEN+=("| 1 | Recorrido de extremo a extremo | OK: todas las comprobaciones pasaron |")
else RESUMEN+=("| 1 | Recorrido de extremo a extremo | FALLO: ver detalle |"); fi

if bloque 2 "Carga (60 tickets, 5 en paralelo)" ./scripts/prueba-carga.sh "$API" 60 5; then
  RESUMEN+=("| 2 | Carga | OK: ningún ticket aceptado se perdió |")
else RESUMEN+=("| 2 | Carga | FALLO: faltan tickets |"); fi

OUT3=$(bloque 3 "Límite de peticiones (200 tickets, 40 en paralelo)" ./scripts/prueba-carga.sh "$API" 200 40); RC3=$?
echo "$OUT3"
if [[ $RC3 -eq 0 ]] && grep -q ' 429$' <<<"$OUT3"; then
  RESUMEN+=("| 3 | Límite de peticiones | OK: aparecieron respuestas 429 y todo lo aceptado quedó guardado |")
elif [[ $RC3 -eq 0 ]]; then
  RESUMEN+=("| 3 | Límite de peticiones | Sin 429 (la API no llegó al límite); todo lo aceptado quedó guardado |")
else RESUMEN+=("| 3 | Límite de peticiones | FALLO: faltan tickets |"); fi

if bloque 6 "Mensaje corrupto a la cola (prueba de la DLQ y la alarma)" \
     aws sqs send-message --queue-url "$COLA" --message-body 'esto no es un ticket' --query MessageId --output text; then
  RESUMEN+=("| 6 | Cola de fallidos y alarma | Mensaje enviado. Revisar en ~10 min: el tablero muestra 1 en la DLQ y el jefe recibe la alarma (captura) |")
else RESUMEN+=("| 6 | Cola de fallidos y alarma | No se pudo enviar el mensaje |"); fi

ROL=$(aws iam list-roles --query "Roles[?starts_with(RoleName, '${STACK}-') && contains(RoleName, 'RolConsultas')].RoleName | [0]" --output text 2>/dev/null)
if [[ -n "$ROL" && "$ROL" != "None" ]]; then
  TABLA=$(aws dynamodb describe-table --table-name "${STACK}-tickets" --query Table.TableArn --output text)
  ARN=$(aws iam get-role --role-name "$ROL" --query Role.Arn --output text)
  OUT7=$(bloque 7 "Mínimo privilegio: ¿el rol de consultas puede modificar o borrar tickets?" \
    aws iam simulate-principal-policy --policy-source-arn "$ARN" \
      --action-names dynamodb:UpdateItem dynamodb:DeleteItem --resource-arns "$TABLA" \
      --query "EvaluationResults[].[EvalActionName, EvalDecision]" --output text)
  echo "$OUT7"
  if [[ $(grep -c implicitDeny <<<"$OUT7") -ge 2 ]]; then
    RESUMEN+=("| 7 | Mínimo privilegio | OK: UpdateItem y DeleteItem → implicitDeny |")
  else RESUMEN+=("| 7 | Mínimo privilegio | Revisar: no salió implicitDeny en las dos acciones |"); fi
else
  RESUMEN+=("| 7 | Mínimo privilegio | No aplica: desplegado con LabRole (AWS Academy no deja crear roles, ver ADR-07). Se respalda con la prueba automática AuditoriaDePermisos |")
fi

{
  echo "## Resumen"
  echo
  echo "| # | Prueba | Resultado |"
  echo "|---|---|---|"
  printf '%s\n' "${RESUMEN[@]}"
  echo
  echo "Pendientes a mano: 4 correo al usuario (captura) · 5 alerta de SLA con \`./scripts/preparar-demo.sh $EQUIPO\` (captura) · 6 captura de la alarma · 8 destruir y recrear · 9 Cost Explorer."
} > "$SALIDA.tmp" && cat "$SALIDA" >> "$SALIDA.tmp" && mv "$SALIDA.tmp" "$SALIDA"

echo; echo "== Resumen"; printf '%s\n' "${RESUMEN[@]}"
echo; echo "Resultados completos en $SALIDA"
echo "Para el README:  URL demo = $SITIO"
