"""Check the exported Flutter starter in repository CI without a tenant or database."""
import json
from pathlib import Path
import runpy
import unittest


ROOT = Path(__file__).resolve().parents[1]
NEST = ROOT / 'nest'
StarterTests = runpy.run_path(str(NEST / 'backend-tests/test_workflows.py'))['StarterTests']


class NestCatalogTests(unittest.TestCase):
    def test_picker_and_source(self):
        catalog = json.loads((ROOT / 'apps.json').read_bytes())['apps']
        app, = [app for app in catalog if app['id'] == 'nest']
        self.assertEqual(app, json.loads((NEST / 'template.json').read_bytes()))
        self.assertEqual(app['folder'], 'nest')
        self.assertEqual(app['thumbnail'], 'https://raw.githubusercontent.com/cloudgatedevs/apps/main/nest/banner.png')
        png = (NEST / 'banner.png').read_bytes()
        self.assertEqual(png[:8], b'\x89PNG\r\n\x1a\n')
        self.assertEqual((int.from_bytes(png[16:20], 'big'), int.from_bytes(png[20:24], 'big')), (1320, 600))
        pkg = json.loads((NEST / 'package.json').read_bytes())
        lock = json.loads((NEST / 'package-lock.json').read_bytes())['packages']['']
        self.assertEqual(app['version'], pkg['version'])
        self.assertEqual(pkg['version'], lock['version'])
        self.assertEqual(pkg['cloudgate']['framework'], 'flutter-web')
        self.assertEqual(app['build']['devBuildCommand'], 'npm run build:starter')
        self.assertEqual(app['build']['buildCommand'], 'npm run build:starter:prod')
        self.assertEqual(app['build']['outputDir'], 'dist')
        for item in json.loads((NEST / 'tool/paths.json').read_bytes())['inputs']:
            self.assertTrue((NEST / item).resolve().is_relative_to(NEST))
            self.assertTrue((NEST / item).is_file(), item)
        settings = (NEST / '.env.example').read_text()
        self.assertNotRegex(settings, r'KEY|SECRET|PASSWORD|TOKEN|https?://')
