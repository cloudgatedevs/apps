import json,sqlserver,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class PackageTests(unittest.TestCase):
 def test_manifest_matches_catalogue(self):
  manifest=json.loads((ROOT/'template.json').read_text(encoding='utf8'));catalog=json.loads((ROOT.parent/'apps.json').read_text(encoding='utf8'));self.assertEqual(manifest,next(a for a in catalog['apps'] if a['id']=='jobs'));self.assertEqual(manifest['build']['outputDir'],'dist');self.assertTrue((ROOT/'.env.example').exists())
 def test_production_empty_sandbox_seeded(self):
  bundle=json.loads((ROOT/'.template/workflow-template.json').read_text(encoding='utf8'));template=bundle['Projects'][0]['Template'];self.assertEqual(len(template['Endpoints']),17)
  query_routes = {node['EndpointId'] for node in template['Nodes'] if node['Name'] == 'SnapshotQuery'}
  self.assertEqual(query_routes, {ep['Id'] for ep in template['Endpoints'] if ep['Route'] in ('catalog', 'workspace')})
  for db in template['Databases']:
   c=sqlserver.connect();c.executescript(db['SQLScriptProd']);self.assertEqual(c.execute('SELECT COUNT(*) FROM entities').fetchone()[0],0);c.executescript(db['SQLScriptProd']);c.executescript((ROOT/'.template/sample-data.sql').read_text(encoding='utf8'));self.assertGreater(c.execute('SELECT COUNT(*) FROM entities').fetchone()[0],0);c.close()
 def test_workers_scheduled_and_guarded(self):
  for route in ['automation','notifications','reconcile','refund-reconcile']:
   g=json.loads((ROOT/'cloudgate/workflows'/route/'graph.json').read_text(encoding='utf8'));self.assertTrue(g['Endpoint']['RunOnSchedule']);self.assertIn("value('route')!='Scheduled Job'",next(n['MainScript'] for n in g['Nodes'] if n['Name']=='ScheduledOnly'))
