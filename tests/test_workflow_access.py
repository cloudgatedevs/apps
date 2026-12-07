"""Installation invariants for every exported app workflow, including scheduled jobs."""
import json
from pathlib import Path
import unittest

ROOT=Path(__file__).resolve().parents[1]
APPS=('shop','pos','booking','jobs','courses','events')
PUBLIC={'shop':{'catalog','pages','payments','cart','checkout','contact','newsletter','payment-status'},
        'pos':set(),'booking':{'booking','checkout','payment-status'},
        'jobs':{'catalog'},'courses':{'catalog'},'events':{'catalog'}}

class WorkflowAccessTests(unittest.TestCase):
    def test_every_workflow_has_an_entry_permission_and_preserves_valid_edges(self):
        for app in APPS:
            manifest=json.loads((ROOT/app/'template.json').read_text(encoding='utf8'))
            permissions={p['route']:p for p in manifest['workflowAccess']['permissions']}
            bundle=json.loads((ROOT/app/'.template/workflow-template.json').read_text(encoding='utf8'))['Projects'][0]['Template']
            self.assertEqual(set(permissions),{e['Route'] for e in bundle['Endpoints']})
            self.assertEqual({p['route'] for p in permissions.values() if p['public']},PUBLIC[app])
            for endpoint in bundle['Endpoints']:
                with self.subTest(app=app,route=endpoint['Route']):
                    nodes={n['Id']:n for n in bundle['Nodes'] if n['EndpointId']==endpoint['Id']}
                    entry=nodes[endpoint['NodeId']];policy=permissions[endpoint['Route']]
                    self.assertEqual(entry['NodeType'],9)
                    self.assertEqual(entry['IdpAuthorizePermission'],policy['key'])
                    self.assertEqual(entry['IdpAuthorizeAllowAnonymous'],policy['public'])
                    self.assertEqual(endpoint['AllowAnonymous'],policy['public'])
                    self.assertIn(entry['IdpOuputType'],(1,2,3))
                    self.assertIn(entry['NodeId'],nodes)
                    if policy['scheduled'] or endpoint['Route'].startswith('admin-'):
                        self.assertFalse(policy['public']);self.assertEqual(policy['roles'],['Admin'])
                    for node in nodes.values():
                        for edge in ('NodeId','PositiveNodeId','NegativeNodeId','ThreadEntryNodeId'):
                            if node.get(edge):self.assertIn(node[edge],nodes)

    def test_no_browser_signing_configuration_and_latest_sdk_is_locked(self):
        for app in APPS:
            for file in [ROOT/app/'.env.example',*(ROOT/app/'src').rglob('*.js')]:
                self.assertNotRegex(file.read_text(encoding='utf8'),r'VITE_(?:CLOUDGATE_)?API_(?:KEY|SECRET)|\{\{api(?:Key|Secret)\}\}')
            lock=json.loads((ROOT/app/'package-lock.json').read_text(encoding='utf8'))['packages']
            self.assertEqual(lock['node_modules/@cloudgatedevs/cloudgate-client-react']['version'],'0.3.0')
            self.assertEqual(lock['node_modules/@cloudgatedevs/cloudgate-client']['version'],'0.8.0')

if __name__=='__main__':unittest.main()
