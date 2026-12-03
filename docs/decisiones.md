# Decisiones de arquitectura

Cada decisión responde a una historia de [historias.md](historias.md) y sigue el mismo formato: contexto, decisión, alternativa descartada y consecuencias. Al final está la revisión contra los 6 pilares del marco Well-Architected.

| # | Decisión | Historia que la origina |
|---|---|---|
| ADR-01 | Cómputo sin servidor (Lambda) | HU-NF-01 |
| ADR-02 | Ingreso asincrónico con SQS y cola de fallidos | HU-01.2, HU-NF-02 |
| ADR-03 | DynamoDB bajo demanda en lugar de RDS | HU-NF-01 |
| ADR-04 | Concurrencia con escritura condicional | HU-02.2, HU-NF-03 |
| ADR-05 | Notificaciones con Streams y SNS filtrado | HU-05.1 |
| ADR-06 | Un solo template con código embebido | HU-NF-04 |
| ADR-07 | Un rol IAM por función | HU-NF-05 |
| ADR-08 | Observabilidad: tablero, alarma y registros con retención | HU-NF-06 |
| ADR-09 | SLA con una regla programada | HU-EX-01 |
| ADR-10 | Sin autenticación en esta versión (riesgo aceptado) | — |
| ADR-11 | De un servidor con Docker a serverless | HU-NF-08, HU-NF-01 |
| ADR-12 | Terraform para la versión 1, CloudFormation para la final | HU-NF-12, HU-NF-04 |
| ADR-13 | Seguridad dentro del pipeline (DevSecOps) | HU-NF-11 |

---

## ADR-01 · Cómputo sin servidor (Lambda) en lugar de contenedores o servidores

- **Contexto:** la carga es baja e intermitente (una oficina, en horario laboral) y el presupuesto es de máximo 10 USD al mes. El enunciado permite «Lambda o ECS».
- **Decisión:** API Gateway (HTTP API) con siete funciones Lambda en Python 3.12.
- **Descartado:** ECS Fargate detrás de un balanceador. Solo el balanceador cuesta unos 16 USD al mes y una tarea mínima encendida todo el mes unos 9 USD: se rompe el presupuesto sin atender un ticket. Un servidor EC2 propio cuesta unos 12 USD al mes (ver ADR-11).
- **Consecuencias:** costo casi nulo en reposo, escalado automático y sin sistema operativo que parchar. A cambio, la primera llamada tras un rato inactivo tarda unos cientos de milisegundos más (arranque en frío), algo aceptable en una mesa de ayuda.

## ADR-02 · Ingreso asincrónico con SQS y cola de mensajes fallidos

- **Contexto:** restricción del enunciado («los tickets entran por cola asincrónica») y riesgo de picos (lunes a primera hora).
- **Decisión:** `POST /tickets` solo valida y publica en SQS, y responde `202`. Una función *worker* consume en lotes de hasta 10 y guarda.
- **Detalles:** si un mensaje falla 3 veces pasa a una cola de fallidos (DLQ) que lo conserva 14 días; solo se reintenta el mensaje que falló y no todo el lote; como máximo corren 2 workers en paralelo, para que la base de datos reciba un ritmo controlado. Explicación completa en [patron-cola.md](patron-cola.md).
- **Descartado:** escribir directo en la base de datos (se pierden tickets si falla) y SQS FIFO (más costosa y con menor capacidad; el orden de atención lo da el índice de la tabla, no la cola de ingreso).
- **Consecuencias:** el ticket aparece unos segundos después de crearlo (consistencia eventual). La página lo maneja consultando hasta que aparece.

## ADR-03 · DynamoDB bajo demanda en lugar de RDS

- **Decisión:** una tabla `tickets` con clave `ticketId` y dos índices: `porEstado` (estado + fecha, la cola que ve el agente) y `porEmail` (correo + fecha, «mis tickets»).
- **Descartado:** RDS. La instancia más pequeña cuesta entre 12 y 15 USD al mes con su disco, está siempre encendida y exige una red privada (VPC).
- **Consecuencias:** se paga por operación y no hay servidor que administrar. Las métricas leen la tabla completa (`Scan`): correcto para miles de tickets; con cientos de miles habría que precalcular los totales (trabajo futuro).

## ADR-04 · Concurrencia con escritura condicional

- **Problema:** dos agentes pulsan *Tomar* sobre el mismo ticket al mismo tiempo.
- **Decisión:** la actualización lleva una condición (`estado = PENDIENTE`). DynamoDB garantiza que solo una gana; la otra recibe `409 Conflict`. Lo mismo al resolver: solo el agente asignado y solo si está `EN_PROCESO`.
- **Descartado:** leer el ticket y luego escribirlo. Entre la lectura y la escritura otro agente puede adelantarse (condición de carrera).

## ADR-05 · Notificaciones con DynamoDB Streams y SNS filtrado

- **Decisión:** cada cambio en la tabla genera un evento en el Stream. La función `notificar` publica en un tema de SNS con el atributo `email`. Cada usuario queda suscrito, al crear su primer ticket, con un **filtro** por su correo: solo recibe lo suyo.
- **Por qué Streams:** las funciones de la API no saben nada de correos (bajo acoplamiento). Cualquier cambio de estado futuro notifica sin tocar código.
- **Descartado:** SES. En modo de prueba exige verificar cada destinatario y salir de ese modo requiere una solicitud a AWS. SNS funciona de inmediato; a cambio, cada usuario confirma su suscripción una vez.
- **Detalle:** los correos del dominio reservado `example.com` (datos y pruebas de carga) nunca se suscriben.

## ADR-06 · Un solo template de CloudFormation con el código embebido

- **Contexto:** el curso exige recrear todo con `aws cloudformation deploy --template-file iac/main.yaml …` y sugiere, idealmente, stacks anidados o por capa.
- **Decisión:** un único `iac/main.yaml`, organizado por capas (datos, mensajería, seguridad, cómputo, API, frontend, observabilidad), con parámetros y salidas. El código de las funciones va dentro del template.
- **Por qué no anidado:** los stacks anidados obligan a subir antes los templates hijos a S3 (`aws cloudformation package`). Ese paso previo rompe el «un solo comando desde cero». Las capas quedan separadas por secciones del mismo archivo.
- **Límites que se vigilan con pruebas:** cada función debe caber en 4.096 caracteres y el template completo en 51.200 bytes; por encima de eso el comando exigiría un bucket (`--s3-bucket`).
- **Consecuencia:** si el sistema crece, el siguiente paso es dividir en stacks por capa y empaquetar el código desde el pipeline.

## ADR-07 · Un rol IAM por función (mínimo privilegio)

- **Decisión:** siete funciones, siete roles. Cada rol lista acciones exactas sobre los recursos de este proyecto; ninguna política usa `*` como acción ni como recurso completo, y ningún rol puede borrar tickets.
- **Origen:** la auditoría encontró que la primera versión compartía roles entre funciones (hallazgo H1 de [seguridad.md](seguridad.md)).
- **Excepción:** las cuentas de AWS Academy no dejan crear roles. Con `CrearRolesIam=false` las funciones usan el rol existente (`LabRole`) y el mínimo privilegio no aplica.

## ADR-08 · Observabilidad: tablero, alarma y registros con retención

- **Métricas de negocio** (tiempos, tickets por agente, SLA): en la vista Jefe de la página.
- **Métricas técnicas:** un tablero de CloudWatch creado por el template (mensajes en cola, mensajes fallidos, peticiones y errores).
- **Alarma:** si un mensaje llega a la cola de fallidos, el jefe recibe un correo. No depende de que alguien mire el tablero.
- **Registros:** cada función tiene su grupo de registros declarado en el template, con retención de 14 días, para que no crezcan sin límite ni queden huérfanos al destruir el entorno.

## ADR-09 · SLA con una regla programada de EventBridge

- **Decisión:** una regla dispara cada hora la función `sla`. Esta consulta los `PENDIENTE` creados hace más de 24 horas, alerta al jefe por SNS y marca el ticket para no repetir.
- **Consecuencia:** la alerta llega, como máximo, una hora después de vencer el plazo. Se puede bajar a 15 minutos sin costo relevante.

## ADR-10 · Sin autenticación en esta versión (riesgo aceptado)

- **Riesgo:** cualquiera con la URL puede usar la API y escribir cualquier nombre de agente.
- **Mitigación actual:** límite de 10 peticiones por segundo, validación de transiciones y datos ficticios.
- **Corrección propuesta:** Amazon Cognito con grupos y un autorizador JWT en la API; el agente saldría del token y no del formulario. Requiere servir la página por HTTPS (CloudFront), porque Cognito no acepta direcciones de retorno HTTP.

## ADR-11 · De un servidor con Docker (versión 1) a serverless (versión 2)

- **Versión 1 (hito «Servicio en línea»):** toda la aplicación en un contenedor Docker (`app/`) sobre un servidor EC2 propio (`iac/servidor.yaml`). Misma página y misma API; cola en memoria y base de datos SQLite.
- **Qué mostró la revisión de esa versión:**

| Pilar | Problema de la versión 1 |
|---|---|
| Costo | Unos 12 USD al mes encendida todo el día: supera el presupuesto sin atender un ticket |
| Fiabilidad | Un solo servidor: si se cae, no hay servicio. La cola vive en memoria: un reinicio pierde lo que no se había guardado |
| Operación | Hay que parchar el sistema operativo y Docker, y vigilar el disco |
| Rendimiento | Capacidad fija: un pico grande rechaza conexiones |
| Seguridad | Un puerto abierto a internet que administrar |

- **Decisión:** la versión final reemplaza cada pieza por un servicio administrado (la tabla de equivalencias está en [`app/README.md`](../app/README.md)): el servidor web por S3 y API Gateway, la cola en memoria por SQS, SQLite por DynamoDB, el hilo de SLA por EventBridge y el registro de «correos» por SNS.
- **Qué se conserva:** el contrato de la API y la página no cambiaron; por eso las mismas pruebas (`scripts/demo.sh`) corren contra las dos versiones. La imagen Docker sigue sirviendo para desarrollo local y como plan B de la demo.

## ADR-12 · Terraform para la versión 1, CloudFormation para la versión final

- **Contexto:** la semana 11 pide levantar el entorno del proyecto (grupo de seguridad e instancia con Docker) con Terraform. La versión final ya está en CloudFormation y el curso exige recrearla con `aws cloudformation deploy`.
- **Decisión:** la versión 1 tiene también su versión en Terraform ([`iac/terraform/`](../iac/terraform/)), equivalente a `iac/servidor.yaml`. La versión final se queda en CloudFormation.
- **Por qué no migrar todo a Terraform:** todo el sistema es AWS, CloudFormation guarda el estado sin bucket externo ni archivo que proteger, y el comando de despliegue del curso es de CloudFormation.
- **Descartado:** un solo lenguaje para todo. Migrar `main.yaml` (unos 40 recursos) a Terraform no aporta valor al usuario y obliga a guardar y proteger un archivo de estado.
- **Consecuencias:** el estado de Terraform (`terraform.tfstate`) queda fuera de Git (`.gitignore`); en equipo iría a un bucket S3 privado con bloqueo. La región es una variable en las dos herramientas: cambiar de región es revisar y aplicar un plan. Una prueba automática revisa el código Terraform antes de aplicarlo: sin credenciales, sin SSH abierto, sin comodines y con tamaños acotados.

## ADR-13 · Seguridad dentro del pipeline (DevSecOps)

- **Contexto:** el pipeline desplegaba en cuanto pasaban las pruebas funcionales; nada impedía subir una llave al repositorio ni desplegar una imagen con vulnerabilidades conocidas.
- **Decisión:** Gitleaks como primera etapa (secretos), validación de CloudFormation y Terraform, y Trivy sobre la imagen antes de publicarla. Cualquier hallazgo alto o crítico detiene el pipeline. Los escáneres corren en contenedores con versión fija: no hay que instalarlos en la instancia y no cambian solos.
- **Descartado:** revisar la seguridad solo al final (auditoría manual de la semana 12). Llega tarde: el error ya estaría en producción.
- **Consecuencias:** el pipeline tarda un poco más. Trivy usa `--ignore-unfixed` para no bloquear por vulnerabilidades que aún no tienen parche; si la imagen base publica una alta con parche, el pipeline queda rojo hasta actualizar la imagen. Detalle en [devops.md](devops.md).

---

# Revisión contra los 6 pilares

Autoevaluación del taller de la semana 9: **1** riesgo alto, **2** riesgo medio, **3** sin riesgo visible. Se califican las dos versiones para que se vea por qué se cambió de arquitectura (ADR-11).

| Pilar | Pregunta de fondo | V1 | Final | Evidencia (versión final) | Riesgo pendiente |
|---|---|:-:|:-:|---|---|
| **Excelencia operativa** | ¿Cómo se opera, se cambia y se aprende de las fallas? | 2 | 3 | Todo en código (CloudFormation y Terraform), pipeline CI/CD, pruebas automáticas, tablero, alarma de mensajes fallidos y registros con retención | No hay alarmas de errores por función |
| **Seguridad** | ¿Quién puede hacer qué, y cómo se protegen los datos? | 2 | 2 | Un rol por función sin comodines, cifrado en reposo, API por HTTPS, entrada validada, límite de peticiones, escaneo de secretos e imagen en el pipeline (ADR-13) | API sin autenticación y página por HTTP (ADR-10) |
| **Fiabilidad** | ¿Se recupera solo cuando algo falla? | 1 | 3 | Cola con reintentos y DLQ, worker idempotente, escritura condicional, servicios administrados en varias zonas de disponibilidad. Recrear todo: un comando | Sin copias de seguridad de la tabla (activar recuperación a un punto en el tiempo en producción) |
| **Eficiencia de rendimiento** | ¿Usa los recursos adecuados para la carga? | 2 | 3 | Funciones de 128 a 256 MB, índices para las consultas frecuentes, procesamiento por lotes | Las métricas leen toda la tabla (ADR-03) |
| **Optimización de costos** | ¿Se paga solo por lo que aporta valor? | 1 | 3 | Pago por uso, sin red privada ni balanceador, HTTP API, tope de peticiones, registros con vencimiento. ≈ 0,9 USD/mes frente a ≈ 11,9 de la V1 | El tablero es gratuito solo dentro de los 3 primeros de la cuenta |
| **Sostenibilidad** | ¿Cuánta energía y hardware consume para lo que entrega? | 1 | 3 | Sin servidores ociosos: los recursos solo consumen cuando llega trabajo. La V1 se destruye con `terraform destroy` al terminar | — |

**Preguntas guía del taller, respondidas para la versión final:**

- *Si se borra todo, ¿cuánto tarda volver?* Unos minutos: `./scripts/deploy.sh` recrea el stack y carga los datos de prueba. La V1: `terraform apply` y 2-3 minutos de arranque. Los tickets reales se perderían sin copias (riesgo pendiente de fiabilidad).
- *¿El puerto 22 está abierto a internet?* No, en ninguna versión. Una prueba automática lo impide en Terraform.
- *¿Cuánto costaría al mes encendida?* ≈ 0,9 USD (final) · ≈ 11,9 USD (V1). Detalle en [costos.md](costos.md).
- *¿Qué pasa si un contenedor se cae a medianoche?* V1: Docker lo reinicia (`restart: unless-stopped`), pero si cae la instancia no hay servicio. Final: no hay contenedores; Lambda reintenta y lo que falla 3 veces va a la DLQ y dispara la alarma.

## Diagrama actual y diagrama objetivo

- **Actual:** [arquitectura.png](arquitectura.png) (lo desplegado hoy; debe coincidir con la consola).
- **Objetivo:** lo mismo más los riesgos pendientes resueltos. En líneas punteadas lo planeado:

```mermaid
flowchart LR
  U[Usuarios] --> CF[CloudFront + HTTPS]:::plan
  CF --> S3[S3 · página]
  CF --> APIGW[API Gateway]
  COG[Cognito · grupos]:::plan -.autorizador JWT.-> APIGW
  APIGW --> L[Lambdas]
  L --> SQS[SQS + DLQ] --> W[Worker] --> DDB[(DynamoDB)]
  DDB -.PITR · copias.-> BK[Recuperación a un punto en el tiempo]:::plan
  DDB --> ST[Streams] --> SNS[SNS · correos]
  L -.errores por función.-> CW[CloudWatch · alarmas]:::plan
  classDef plan stroke-dasharray: 5 5
```
