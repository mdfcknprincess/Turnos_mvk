# Guía de despliegue y pruebas

Todo el código, la infraestructura, las pruebas automáticas y la documentación ya están en el repositorio. Esta guía cubre solo lo que **necesita una cuenta de AWS y una persona**: desplegar, probar, tomar capturas y completar los datos reales. Tiempo total: unas 2 horas, repartibles entre el equipo.

> Reemplacen en todos los comandos `<equipo>` por el nombre del equipo (minúsculas, sin espacios, por ejemplo `mvk`) y `<correo-jefe>` por un correo real al que tengan acceso.

## Estado del proyecto frente al curso

| Hito del curso | Estado | Qué falta (lo hace esta guía) |
|---|---|---|
| Sem 5 · Ficha del caso | ✅ En el README | Poner el nombre del equipo (paso 7) |
| Sem 6–7 · Servicio en línea (servidor + Docker) | ✅ Código listo | Levantarlo en AWS (paso 4) |
| Sem 9–10 · Arquitectura, Nota 2 | ✅ Diagrama, 13 decisiones, pilares calificados | Diagrama objetivo con íconos de AWS en diagrams.net (paso 7) |
| Sem 10 · DevOps y Jenkins (Lab 05) | ✅ Jenkinsfile, Jenkins se instala solo | Configurar el pipeline y las capturas (paso 5) |
| Sem 11 · IaC y Terraform (Lab 06) | ✅ `iac/terraform/` | `plan`, `apply`, `destroy` y capturas (pasos 4 y 6) |
| Sem 11–12 · CI/CD + todo en CloudFormation | ✅ CI en verde, `iac/main.yaml` | Desplegar (paso 2) |
| Sem 13–14 · Seguridad y costos | ✅ Auditoría y estimación de costos | Costo real y evidencias (pasos 3 y 7) |
| Sem 16 · Sustentación | ✅ Presentación y `scripts/preparar-demo.sh` | Ensayar con el entorno desplegado |
| Historias como issues y tablero | ✅ Issue *Hito 0* y 20 historias (#4 a #24) en 6 hitos; 12 ya cerradas con evidencia | Cerrar las 9 abiertas tras probar (paso 8) y crear el tablero |

## 1. Abrir la terminal de AWS

1. AWS Academy → **Learner Lab** → **Start Lab** y esperar a que el punto quede en verde → clic en **AWS**.
2. En la consola, región **N. Virginia (us-east-1)**, abrir **CloudShell** (ícono `>_` arriba a la derecha). Ya trae la CLI de AWS con las credenciales del laboratorio, Git y Python.
3. Clonar el repositorio:

```bash
git clone https://github.com/mdfcknprincess/Turnos_mvk.git
cd Turnos_mvk
```

> CloudShell conserva la carpeta de inicio entre sesiones: en la próxima sesión basta con `cd Turnos_mvk && git pull`.

## 2. Desplegar la versión final (serverless)

```bash
./scripts/deploy.sh <equipo> <correo-jefe> LabRole
```

Tarda unos 5 minutos. `LabRole` es obligatorio en AWS Academy, porque no deja crear roles. Al terminar muestra la URL de la página y de la API.

- Al correo del jefe llega **AWS Notification - Subscription Confirmation** (revisen el correo no deseado): **confirmen la suscripción** o no llegarán las alertas.
- Abran la URL de la página: la vista Jefe debe mostrar los 14 tickets de prueba.

Si algo falla, la tabla «Si algo falla» de [iac/README.md](iac/README.md) tiene las causas frecuentes.

## 3. Probar la versión final

```bash
./scripts/verificar-aws.sh <equipo>
```

Corre en un solo paso el recorrido de extremo a extremo, la prueba de carga, el límite de peticiones, el envío de un mensaje corrupto a la cola y la revisión de permisos. Deja todo en `evidencias/resultados-aws.md`. Descárguenlo con **Actions → Download file** de CloudShell (ruta `Turnos_mvk/evidencias/resultados-aws.md`).

Pruebas que necesitan a una persona. Guarden las capturas en `evidencias/` con el nombre indicado:

| Prueba | Cómo | Captura |
|---|---|---|
| Correo al usuario | En la página, crear un ticket con **su** correo, confirmar la suscripción que llega, y en la vista Agente tomarlo y resolverlo | `aws-correo-usuario.png` (los correos de EN_PROCESO y RESUELTO) |
| Alerta de SLA | `./scripts/preparar-demo.sh <equipo>` | `aws-alerta-sla.png` (correo del jefe con `T-SEED010` y `T-SEED011`) |
| Alarma de la cola de fallidos | Unos 10 minutos después del script del paso 3, abrir la `DashboardUrl` | `aws-tablero-dlq.png` y el correo de alarma `aws-alarma-dlq.png` |
| Las tres vistas | Página: Usuario, Agente y Jefe | `aws-vista-usuario.png`, `aws-vista-agente.png`, `aws-vista-jefe.png` |

## 4. Servidor con Terraform y Jenkins (Labs 05 y 06)

Averigüen la IP pública del navegador en https://checkip.amazonaws.com y ejecuten en CloudShell:

```bash
cd ~/Turnos_mvk && git pull
./scripts/lab-jenkins.sh <equipo> <su-ip>      # muestra el plan (2 to add) y pide confirmar con "si"
./scripts/lab-jenkins.sh <equipo> clave        # unos 8 minutos después: dirección, usuario y clave
```

## 5. Probar el pipeline de Jenkins

Jenkins ya trae creado el trabajo `turnos-mvk`, con su primer build en marcha. Para probarlo, cambien un título en `frontend/index.html` desde GitHub y esperen unos 4 minutos. Para usar otra rama y no tocar `main`, agréguenla al final: `./scripts/lab-jenkins.sh <equipo> <su-ip> demo-jenkins`.

## 6. Destruir

```bash
./scripts/lab-jenkins.sh <equipo> destruir
```

El stack serverless del paso 2 puede quedarse: sin uso cuesta casi cero.

## 7. Completar los datos reales

| Archivo | Qué completar | De dónde sale |
|---|---|---|
| `README.md` | Nombre del equipo (título), URL demo, URL de la instancia, costo real, `gtn-<equipo>` en el comando | Paso 2 (`SitioWebUrl`), paso 4 (`url`), Cost Explorer |
| `docs/pruebas.md` · sección 5 | Columna «Resultado obtenido» | Resumen de `evidencias/resultados-aws.md` y las capturas |
| `docs/costos.md` · costo real | Costo por servicio | **Cost Explorer** filtrando por el tag `Equipo`. Si AWS Academy no lo permite, el gasto que muestra el Learner Lab («Used $X of $50») con una captura |
| `docs/devops.md` · DORA | Las cuatro cifras `[completar]` | Historial de builds de Jenkins: cuántos verdes, cuánto tarda cada uno, cuántos rojos |
| `docs/` | Diagrama objetivo con íconos oficiales de AWS en app.diagrams.net (*More Shapes → AWS*), guardado como `docs/arquitectura-objetivo.png` | Mermaid de la sección «Diagrama actual y diagrama objetivo» de `docs/decisiones.md` |

**Para no hacer muchos commits:** pasen a Claude Code los archivos y capturas (o pónganlos en la carpeta local del repo). Claude completa los documentos y lo sube todo en un solo pull request.

## 8. Issues e hitos en GitHub

Ya están creados el issue *Hito 0* y un issue por historia (`HU-XX`) con sus criterios de aceptación, agrupados en los hitos del curso. Los que ya quedaron comprobados con las pruebas automáticas están cerrados, con la evidencia en un comentario. Los que siguen abiertos se cierran cuando se haga la prueba en AWS correspondiente:

| Issue abierto | Se cierra cuando |
|---|---|
| #24 Hito 0 · Ficha del caso | El README tiene el nombre del equipo |
| #10 HU-05.1 Correo por cambio de estado | Llega el correo del paso 3 |
| #11 HU-EX-01 Alerta de SLA | Llega la alerta del paso 3 |
| #15 HU-NF-04 Entorno reproducible | Funciona el paso 2 |
| #17 HU-NF-06 Fallos técnicos | Llega la alarma de la cola de fallidos |
| #19 HU-NF-08 Servidor propio con Docker | Funciona la `url` del paso 4 |
| #20 HU-NF-09 Pipeline CI/CD | Funciona el paso 5 |
| #21 HU-NF-10 Informe de costos | Se completa el costo real |
| #23 HU-NF-12 Terraform | Pasos 4 y 6 |

Lo más simple: cuando Claude suba las evidencias en un solo pull request, ese pull request cierra los que correspondan (`Closes #N`).

**Tablero (Backlog → En curso → Hecho):** GitHub → pestaña **Projects** → *New project* → plantilla **Board** → *Add items* y agregar los issues del repositorio. Para que Claude lo cree, ejecuten una vez `& "C:\Program Files\GitHub CLI\gh.exe" auth refresh -s project`.

## 9. Despliegue continuo desde GitHub (opcional)

El flujo `cd.yml` despliega solo cada cambio a `main`, pero necesita las credenciales del laboratorio, y estas caducan en cada sesión. En GitHub → **Settings → Secrets and variables → Actions**:

- **Secrets:** `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`. Salen de Learner Lab → **AWS Details → AWS CLI: Show**; hay que actualizarlos al iniciar cada sesión.
- **Variables:** `EQUIPO` = `<equipo>`, `EMAIL_JEFE` = `<correo-jefe>`, `ROL_EXISTENTE` = `LabRole`.

Sin esto el flujo termina en verde con un aviso y no despliega nada. Para el curso basta con el paso 2.

## 10. Antes de la sustentación

```bash
cd ~/Turnos_mvk && git pull
./scripts/deploy.sh <equipo> <correo-jefe> LabRole     # por si cambió algo
./scripts/preparar-demo.sh <equipo>                    # restaura los 14 tickets y dispara la alerta de SLA
```

Plan B si falla el navegador en la demo: `./scripts/demo.sh <ApiUrl>` muestra el recorrido completo en la terminal.
