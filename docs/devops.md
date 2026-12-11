# DevOps en el proyecto

Cómo se lleva un cambio de una línea de código hasta la mesa de ayuda en producción sin pasos manuales, y cómo sabemos que funciona. Corresponde a la semana 10 (DevOps y Jenkins) y a la 11 (infraestructura como código).

## 1. CALMS aplicado al equipo

| Letra | Qué significa | Cómo lo hacemos aquí | Evidencia |
|---|---|---|---|
| **C**ultura | Responsabilidad compartida, errores sin culpables | Cualquier integrante puede desplegar y reparar siguiendo la guía. Un build rojo se revisa en equipo: se busca la causa, no a la persona | Historial de builds en Jenkins |
| **A**utomatización | Construir, probar y desplegar sin pasos manuales | Jenkins (versión 1) y GitHub Actions (versión final) hacen todo el recorrido. La infraestructura sale de código: CloudFormation y Terraform | [`Jenkinsfile`](../Jenkinsfile), [`.github/workflows/`](../.github/workflows/), [`iac/`](../iac/) |
| **L**ean | Lotes pequeños, sin esperas | Un cambio por commit o pull request. El pipeline tarda minutos, así que no se acumulan cambios para «el día del despliegue» | Commits pequeños en `main` |
| **M**edición | Decidir con datos | Métricas DORA (sección 3) y tablero de CloudWatch con alarma de mensajes fallidos | [decisiones.md · ADR-08](decisiones.md) |
| **S** · Compartir (*Sharing*) | Conocimiento abierto | Todo está escrito en el repositorio: decisiones, cómo desplegar, cómo diagnosticar. Nadie es «la única persona que sabe desplegar» | Este documento, [`iac/README.md`](../iac/README.md) |

## 2. El flujo de cinco pasos

| Paso | Versión 1 (Jenkins en la EC2) | Versión final (GitHub Actions + CloudFormation) |
|---|---|---|
| **1 · Código** | Commit a `main` en GitHub. Jenkins lo detecta por sondeo cada ~2 min (`pollSCM('H/2 * * * *')`) | Commit o pull request a `main` |
| **2 · Construir** | `docker build` de la imagen `gtn-app` | Se empaqueta la plantilla (el código de las funciones va dentro) |
| **3 · Probar** | Gitleaks · cfn-lint · `terraform validate` · pruebas unitarias · Trivy sobre la imagen | Mismas pruebas en el CI (`ci.yml`), que corre en cada pull request |
| **4 · Publicar** | La imagen aprobada queda en el registro local con la etiqueta del build (`gtn-app:<N>`) | La versión queda en el historial del stack de CloudFormation |
| **5 · Desplegar** | `docker run` de la imagen aprobada en lugar del contenedor anterior (los tickets se conservan en el volumen) y verificación de `/salud` | `scripts/deploy.sh` y prueba de extremo a extremo contra lo desplegado (`cd.yml`) |

Los pasos 1 a 3 son **integración continua** (CI); los pasos 4 y 5, **despliegue continuo** (CD). Usamos *despliegue* continuo y no solo *entrega* continua: si todo pasa, el cambio llega a producción sin que nadie apruebe a mano. La aprobación humana está antes, en la revisión del pull request.

**Si una etapa falla, las siguientes no se ejecutan:** el sitio público sigue con la versión anterior. Lo comprobamos el 11 de diciembre de 2026 renombrando `frontend/index.html`: el build #3 falló en la etapa *Pruebas* y el sitio siguió en línea ([etapas](../evidencias/J2.png)).

### Seguridad dentro del pipeline (DevSecOps)

| Qué se revisa | Herramienta | Dónde | Si encuentra algo |
|---|---|---|---|
| Llaves o contraseñas en el código | Gitleaks | Primera etapa de Jenkins y trabajo `seguridad` del CI | Se detiene el pipeline |
| Plantillas de CloudFormation | cfn-lint | Etapa *Validar IaC* | Se detiene |
| Código Terraform: formato, sintaxis, SSH abierto, comodines, credenciales, tamaño | `terraform validate` + [`tests/test_terraform.py`](../tests/test_terraform.py) | *Validar IaC* y *Pruebas* | Se detiene |
| Permisos IAM sin comodines | [`tests/test_plantilla.py`](../tests/test_plantilla.py) | *Pruebas* | Se detiene |
| Vulnerabilidades altas o críticas en la imagen | Trivy (`--ignore-unfixed`) | Después de construir, antes de publicar | Se detiene |

Las credenciales nunca van en el `Jenkinsfile` ni en los `.tf`: en Jenkins se usa su almacén de credenciales, en GitHub los *Secrets* del repositorio, y Terraform las lee de `~/.aws/credentials`.

## 3. Métricas DORA

Cómo las medimos con lo que ya tenemos, sin herramientas extra.

| Métrica | Cómo se mide aquí | Antes (proceso por correo, despliegue manual) | Ahora |
|---|---|---|---|
| **Frecuencia de despliegue** | Builds verdes de Jenkins por semana · ejecuciones exitosas de `cd.yml` | No había despliegues: la «aplicación» era el buzón | 2 despliegues en AWS el 10 de diciembre de 2026, con `scripts/deploy.sh` |
| **Tiempo de entrega** | Hora del commit → hora en que termina la etapa *Verificar* (aparece en la consola del build) | — | Menos de 3 minutos, del commit de la corrección (13:30 UTC) al sistema en línea (13:33) |
| **Tasa de fallas** | Despliegues que obligaron a revertir ÷ despliegues totales | — | 1 de 2: el primer despliegue falló por la importación de `cfnresponse` (#26) |
| **Tiempo de recuperación** | Desde que se detecta la falla hasta el build verde siguiente (revertir el commit) | — | Unos 33 minutos, de la falla (13:00 UTC) al sistema en línea (13:33) |

Volver atrás en la versión 1 sin esperar un build: `docker rm -f soporte-ti && docker run -d --name soporte-ti --restart unless-stopped -p 80:8080 -v soporte-datos:/data gtn-app:<N-anterior>`.

## 4. Configurar Jenkins (Lab 05)

1. Jenkins se instala solo con Terraform: `instalar_jenkins = true` y `ip_admin = "<su IP>/32"` en `iac/terraform/terraform.tfvars`. El script [`scripts/instalar-jenkins.sh`](../scripts/instalar-jenkins.sh) instala Jenkins con sus complementos, crea el usuario y el pipeline, y lanza el primer build. Desde CloudShell, todo se hace con `./scripts/lab-jenkins.sh <equipo> <su IP>`.
2. El puerto **8080** queda abierto **solo para la IP del equipo**; una prueba automática impide abrirlo a `0.0.0.0/0`.
3. El flujo `Jenkins` de GitHub Actions repite esa instalación en Amazon Linux 2023 y exige que el primer build termine en verde.

| Build | Cambio | Resultado |
|---|---|---|
| #1 | Primera ejecución | Aprobado |
| #2 | Título nuevo en `index.html` | Aprobado: apareció solo en el sitio |
| #3 | `index.html` renombrado a propósito | Falló en *Pruebas*; el sitio no se cayó |
| #4 | Corrección | Aprobado 2 min 28 s después del push |

**Evidencias:** [plan de Terraform](../evidencias/J1.png) · [etapas de los cuatro builds](../evidencias/J2.png) · [título desplegado](../evidencias/J4.png).

## 5. Caso de la semana: la cooperativa de ahorro

Lo que aplicaríamos a la cooperativa, con lo aprendido en este proyecto:

- **Superintendencia (quién aprobó cada cambio y cuándo):** todo cambio entra por pull request con revisión obligatoria; Git y Jenkins guardan quién aprobó, qué se desplegó y a qué hora.
- **Una sola persona despliega de noche:** el despliegue pasa a ser un pipeline que cualquiera dispara y que se puede revertir en minutos.
- **«Ir más rápido = más caídas»:** se demuestra con DORA. Lotes pequeños bajan la tasa de fallas y el tiempo de recuperación; se presenta a gerencia la tendencia de las cuatro métricas mes a mes.
- **Proveedor externo + TI interna:** un solo pipeline compartido y responsabilidad conjunta por el servicio (la C de CALMS), no un «ya lo entregué».
