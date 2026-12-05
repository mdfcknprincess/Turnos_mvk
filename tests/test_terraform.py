"""Revision automatica del codigo Terraform (iac/terraform/*.tf).

Automatiza la lista de la semana 11 «Que revisar antes de aplicar»: credenciales en el
archivo, SSH abierto a internet, permisos con comodin, tamanos que disparan el costo,
tags obligatorios y que el estado no se suba a Git. No necesita Terraform instalado:
la sintaxis la valida "terraform validate" en el pipeline.

    python3 tests/test_terraform.py -v
"""
import glob
import os
import re
import unittest

import util

TF = os.path.join(util.RAIZ, 'iac', 'terraform')
ARCHIVOS = {os.path.basename(r): open(r, encoding='utf-8').read()
            for r in sorted(glob.glob(os.path.join(TF, '*.tf')))}
TODO = '\n'.join(ARCHIVOS.values())
# Sin comentarios, para no confundir el ejemplo del backend o una nota con codigo real
CODIGO = re.sub(r'(?m)^\s*(#|//).*$', '', TODO)

TIPOS_PERMITIDOS = {'t3.micro', 't3.small', 't2.micro'}


def bloques(tipo):
    """Devuelve el cuerpo de cada bloque `tipo { ... }` o `dynamic "tipo" { ... }` contando llaves."""
    for m in re.finditer(r'(?:\b' + tipo + r'|dynamic\s+"' + tipo + r'")\s*\{', CODIGO):
        nivel, i = 1, m.end()
        while nivel and i < len(CODIGO):
            nivel += {'{': 1, '}': -1}.get(CODIGO[i], 0)
            i += 1
        yield CODIGO[m.end():i - 1]


class EstructuraDelLab(unittest.TestCase):
    def test_existen_los_archivos(self):
        for nombre in ('main.tf', 'variables.tf', 'outputs.tf', 'versions.tf'):
            self.assertIn(nombre, ARCHIVOS)

    def test_crea_grupo_de_seguridad_e_instancia(self):
        self.assertRegex(CODIGO, r'resource\s+"aws_security_group"\s+"web"')
        self.assertRegex(CODIGO, r'resource\s+"aws_instance"\s+"web"')
        # El plan debe decir "2 to add": solo dos recursos
        self.assertEqual(len(re.findall(r'(?m)^resource\s+"', CODIGO)), 2)

    def test_output_url(self):
        self.assertRegex(CODIGO, r'output\s+"url"')

    def test_region_es_variable(self):
        self.assertRegex(CODIGO, r'region\s*=\s*var\.region')

    def test_version_del_proveedor_fijada(self):
        self.assertRegex(ARCHIVOS['versions.tf'], r'source\s*=\s*"hashicorp/aws"')
        self.assertRegex(ARCHIVOS['versions.tf'], r'version\s*=\s*"~>\s*\d')

    def test_tags_obligatorios_por_default_tags(self):
        cuerpo = next(bloques('default_tags'), '')
        for tag in ('Curso', 'Equipo', 'Proyecto', 'Ambiente'):
            with self.subTest(tag=tag):
                self.assertRegex(cuerpo, r'\b' + tag + r'\s*=')


class RevisionAntesDeAplicar(unittest.TestCase):
    def test_sin_credenciales_en_el_codigo(self):
        self.assertNotRegex(TODO, r'AKIA[0-9A-Z]{12,}')
        self.assertNotRegex(CODIGO, r'\b(access_key|secret_key|token)\s*=')

    def test_ssh_no_esta_abierto(self):
        for cuerpo in bloques('ingress'):
            desde = int(re.search(r'from_port\s*=\s*(\d+)', cuerpo).group(1))
            hasta = int(re.search(r'to_port\s*=\s*(\d+)', cuerpo).group(1))
            with self.subTest(regla=cuerpo.strip()[:40]):
                self.assertFalse(desde <= 22 <= hasta, 'el puerto 22 no debe abrirse')
                self.assertNotRegex(cuerpo, r'protocol\s*=\s*"-1"', 'ingreso de todo el trafico')

    def test_jenkins_solo_para_la_ip_del_administrador(self):
        reglas = [c for c in bloques('ingress') if re.search(r'from_port\s*=\s*8080', c)]
        self.assertTrue(reglas, 'no hay regla para Jenkins')
        for cuerpo in reglas:
            self.assertNotIn('0.0.0.0/0', cuerpo)
        self.assertRegex(ARCHIVOS['variables.tf'], r'var\.ip_admin\s*!=\s*"0\.0\.0\.0/0"')

    def test_sin_permisos_con_comodin(self):
        self.assertNotRegex(CODIGO, r'"?Action"?\s*[:=]\s*"\*"')
        self.assertNotRegex(CODIGO, r'"?Resource"?\s*[:=]\s*"\*"')

    def test_tipo_de_instancia_acotado(self):
        valores = set(re.findall(r'"([a-z]\d[a-z]?\.\w+)"', CODIGO))
        self.assertTrue(valores, 'no se encontro ningun tipo de instancia')
        self.assertLessEqual(valores, TIPOS_PERMITIDOS)

    def test_disco_cifrado_e_imdsv2(self):
        self.assertRegex(CODIGO, r'encrypted\s*=\s*true')
        self.assertRegex(CODIGO, r'http_tokens\s*=\s*"required"')


class EstadoFueraDeGit(unittest.TestCase):
    def test_gitignore_excluye_estado_y_carpeta_de_trabajo(self):
        with open(os.path.join(util.RAIZ, '.gitignore'), encoding='utf-8') as f:
            reglas = {linea.strip() for linea in f}
        for regla in ('*.tfstate', '*.tfstate.*', '.terraform/', 'terraform.tfvars'):
            with self.subTest(regla=regla):
                self.assertIn(regla, reglas)


if __name__ == '__main__':
    unittest.main()
