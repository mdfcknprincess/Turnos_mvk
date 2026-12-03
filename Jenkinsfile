// Pipeline del curso, adaptado a este proyecto.
// Corre en el Jenkins instalado en la EC2 del proyecto (alli estan docker, pip y la CLI de AWS).
// Los cinco pasos del flujo DevOps: codigo -> construir -> probar -> publicar -> desplegar.
// Los escaneres (Gitleaks, Trivy) y Terraform corren en contenedores: no hay que instalarlos.
pipeline {
  agent any

  // Lab 05: Jenkins pregunta a GitHub cada ~2 minutos; si hay un commit nuevo, arranca solo.
  // (Con webhook seria inmediato, pero exige que GitHub alcance el puerto 8080 de la instancia.)
  triggers { pollSCM('H/2 * * * *') }

  options {
    timeout(time: 20, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }

  environment {
    IMAGEN  = "gtn-app"
    VERSION = "${env.BUILD_NUMBER}"
  }

  stages {
    stage('Secretos') {
      // DevSecOps: si alguien sube una llave o contrasena, el pipeline se detiene aqui
      steps {
        sh '''docker run --rm -v "$WORKSPACE:/repo" zricethezav/gitleaks:v8.18.4 \
                detect --source /repo --no-git --redact --exit-code 1'''
      }
    }
    stage('Validar IaC') {
      steps {
        sh 'pip install cfn-lint 2>/dev/null || pip3 install --user cfn-lint'
        sh 'cfn-lint iac/*.yaml || ~/.local/bin/cfn-lint iac/*.yaml'
        // Terraform (Lab 06): formato y sintaxis, sin credenciales ni estado
        sh '''docker run --rm --user "$(id -u):$(id -g)" -e TF_DATA_DIR=/tmp/tf \
                -v "$WORKSPACE/iac/terraform:/tf" -w /tf --entrypoint sh hashicorp/terraform:1.9 \
                -c "terraform fmt -check -diff && terraform init -backend=false -input=false && terraform validate"'''
      }
    }
    stage('Pruebas') {
      // Pruebas automaticas; solo necesitan Python y PyYAML
      steps {
        sh 'pip install pyyaml 2>/dev/null || pip3 install --user pyyaml'
        sh 'python3 -m unittest discover -s tests'
      }
    }
    stage('Construir imagen') {
      // El contexto es la raiz del repo: la imagen incluye app/server.py y frontend/index.html
      steps { sh 'docker build -f app/Dockerfile -t $IMAGEN:$VERSION -t $IMAGEN:latest .' }
    }
    stage('Escanear imagen') {
      // DevSecOps: vulnerabilidades altas o criticas con parche disponible detienen el pipeline
      steps {
        sh '''docker run --rm -v /var/run/docker.sock:/var/run/docker.sock aquasec/trivy:0.56.2 \
                image --exit-code 1 --severity HIGH,CRITICAL --ignore-unfixed $IMAGEN:$VERSION'''
      }
    }
    stage('Publicar') {
      // Registro local: la imagen aprobada queda etiquetada con el numero de build.
      steps { sh 'docker image ls $IMAGEN' }
    }
    stage('Desplegar') {
      // Reemplaza el contenedor que dejo el arranque de la instancia (mismo nombre, puerto y volumen:
      // los tickets se conservan). No usa docker compose porque Amazon Linux 2023 no lo trae.
      // Volver a una version anterior: cambiar $VERSION por el numero de un build verde anterior.
      steps {
        sh '''docker rm -f soporte-ti 2>/dev/null || true
              docker run -d --name soporte-ti --restart unless-stopped -p 80:8080 \
                -v soporte-datos:/data $IMAGEN:$VERSION'''
      }
    }
    stage('Verificar') {
      steps { sh 'sleep 5 && curl -fsS http://localhost/salud' }
    }
  }
  post {
    success { echo "Despliegue OK (build ${env.BUILD_NUMBER}): la pagina responde en el puerto 80" }
    failure { echo 'Pipeline fallo: revisar el paso en rojo. El sitio publico sigue con la version anterior.' }
  }
}
