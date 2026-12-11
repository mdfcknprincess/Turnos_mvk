#!/usr/bin/env bash
# Instala Jenkins en Amazon Linux 2023 y lo deja listo: usuario, complementos y el pipeline del
# proyecto ya creado y con su primer build en marcha. No hay que pasar por el asistente web.
# Lo ejecuta el arranque de la instancia (iac/terraform/main.tf, instalar_jenkins = true).
#
# Uso: instalar-jenkins.sh <url-del-repo> [rama]
#   SIN_SYSTEMD=1  arranca Jenkins sin systemd (solo para la prueba en un contenedor, jenkins.yml)
set -euo pipefail
REPO="${1:?Uso: instalar-jenkins.sh <url-del-repo> [rama]}"
RAMA="${2:-main}"
TRABAJO=turnos-mvk
CASA=/var/lib/jenkins
PM=https://github.com/jenkinsci/plugin-installation-manager-tool/releases/download/2.17.0/jenkins-plugin-manager-2.17.0.jar

if [[ -z "${SIN_SYSTEMD:-}" && ! -f /swapfile ]]; then
  # Jenkins, Docker y los escaneres no caben holgados en 2 GB de memoria
  dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none
  chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
fi

echo "== Java y Jenkins"
dnf install -y java-21-amazon-corretto-headless
curl -fsSL -o /etc/yum.repos.d/jenkins.repo https://pkg.jenkins.io/rpm-stable/jenkins.repo
dnf install -y jenkins
usermod -aG docker jenkins

echo "== Complementos"
curl -fsSL -o /tmp/pm.jar "$PM"
java -jar /tmp/pm.jar --war /usr/share/java/jenkins.war --plugin-download-directory "$CASA/plugins" \
  --plugins workflow-aggregator git pipeline-stage-view

echo "== Usuario y pipeline"
CLAVE=$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
echo "$CLAVE" > "$CASA/clave-admin"
mkdir -p "$CASA/init.groovy.d" "$CASA/jobs/$TRABAJO"
cat > "$CASA/init.groovy.d/configurar.groovy" <<EOF
import jenkins.model.Jenkins
import hudson.security.*
def j = Jenkins.get()
def usuarios = new HudsonPrivateSecurityRealm(false)
usuarios.createAccount('admin', new File('$CASA/clave-admin').text.trim())
j.setSecurityRealm(usuarios)
def permisos = new FullControlOnceLoggedInAuthorizationStrategy()
permisos.setAllowAnonymousRead(false)
j.setAuthorizationStrategy(permisos)
j.setNumExecutors(1)
// En Amazon Linux /tmp vive en memoria y mide la mitad de la RAM: menos del minimo de 1 GiB que
// pide Jenkins, que por eso se pondria en pausa y dejaria los builds en la fila
hudson.model.ComputerSet.getMonitors().replace(new hudson.node_monitors.TemporarySpaceMonitor("200MiB"))
j.save()
// El primer build activa el sondeo a GitHub que declara el Jenkinsfile
def t = j.getItemByFullName('$TRABAJO')
if (t != null && t.getLastBuild() == null) { t.scheduleBuild2(5) }
EOF
cat > "$CASA/jobs/$TRABAJO/config.xml" <<EOF
<?xml version='1.1' encoding='UTF-8'?>
<flow-definition>
  <description>Construye, prueba, escanea y despliega la version 1 (rama $RAMA)</description>
  <keepDependencies>false</keepDependencies>
  <definition class="org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition">
    <scm class="hudson.plugins.git.GitSCM">
      <configVersion>2</configVersion>
      <userRemoteConfigs>
        <hudson.plugins.git.UserRemoteConfig><url>$REPO</url></hudson.plugins.git.UserRemoteConfig>
      </userRemoteConfigs>
      <branches>
        <hudson.plugins.git.BranchSpec><name>*/$RAMA</name></hudson.plugins.git.BranchSpec>
      </branches>
      <doGenerateSubmoduleConfigurations>false</doGenerateSubmoduleConfigurations>
    </scm>
    <scriptPath>Jenkinsfile</scriptPath>
    <lightweight>false</lightweight>
  </definition>
</flow-definition>
EOF
chown -R jenkins:jenkins "$CASA"
chmod 600 "$CASA/clave-admin"

echo "== Arranque"
OPCIONES="-Djava.awt.headless=true -Djenkins.install.runSetupWizard=false -Xmx512m"
if [[ -n "${SIN_SYSTEMD:-}" ]]; then
  runuser -u jenkins -- env JENKINS_HOME="$CASA" HOME="$CASA" \
    java $OPCIONES -jar /usr/share/java/jenkins.war --httpPort=8080 > /tmp/jenkins.log 2>&1 &
else
  mkdir -p /etc/systemd/system/jenkins.service.d
  printf '[Service]\nEnvironment="JAVA_OPTS=%s"\nTimeoutStartSec=600\n' "$OPCIONES" > /etc/systemd/system/jenkins.service.d/opciones.conf
  systemctl daemon-reload
  systemctl enable --now jenkins
fi
for _ in $(seq 1 60); do
  curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/login | grep -q 200 && break
  sleep 5
done
curl -fsS -o /dev/null http://localhost:8080/login
# Queda en el log de consola de la instancia, que solo ve quien tiene acceso a la cuenta de AWS
echo "JENKINS_CLAVE_INICIAL usuario: admin  clave: $CLAVE"
