"""Offline tests of the packaged graphs and function scripts. SQL is text only."""
import base64
import json
from pathlib import Path
import re
import runpy
import unittest


APP = Path(__file__).resolve().parents[1]
ROOT = APP / '.template'
PACKAGE = runpy.run_path(str(ROOT / 'package.py'))
BUNDLE = json.loads((ROOT / 'workflow-template.json').read_text(encoding='utf-8'))
GRAPH = BUNDLE['Projects'][0]['Template']
METHODS = {'state': 1, 'household': 2, 'save': 2}
HOME = '00000000-0000-4000-8000-000000000001'


def code(route, name):
    if route in ('agenda', 'suggest'):
        return PACKAGE['scripts'](route)[name]
    endpoint, = [e for e in GRAPH['Endpoints'] if e['Route'] == route]
    node, = [n for n in GRAPH['Nodes'] if n['Name'] == name and n['EndpointId'] == endpoint['Id']]
    return node['MainScript']


def run(script, selectors):
    # Replace the selector references, never interpolate input into Python source.
    body = re.sub(r"'\$\{([^}]+)\}'", lambda m: f'selectors[{m[1]!r}]', script)
    scope = {'selectors': selectors}
    exec('def execute():\n    ' + body.replace('\n', '\n    '), scope)
    return json.loads(scope['execute']())


def prepare(route, body=None, actor='42', raw=None, **overrides):
    request = dict(available=True, environment='sbx', queryKeys=[],
                   body=raw if raw is not None else json.dumps(body))
    request.update(overrides)
    context = base64.b64encode(json.dumps(request).encode()).decode()
    return run(code(route, 'NestInput'), {'IdpAuth': actor, 'request:contextBase64': context})


def respond(route, **row):
    return run(code(route, 'NestResult'), {'NestRecords': json.dumps([row])})


def plan():
    return dict(people=[dict(id='a', role='Parent', name='Alex', color='#7041ef')],
                events=[], pending=[], notes=[], lists=[], decks=[], read=True, source='')


class StarterTests(unittest.TestCase):
    def test_reproducible_template_and_empty_sandbox_database(self):
        self.assertEqual(BUNDLE, PACKAGE['bundle']())
        project, = BUNDLE['Projects']
        self.assertEqual(project['Path'], 'nest')
        self.assertEqual(GRAPH['Keys'], [])
        database, = GRAPH['Databases']
        self.assertFalse(database['SelfHosted'])
        self.assertEqual(database['Type'], 3)
        self.assertEqual(database['Server'], '')
        self.assertIsNone(database['FileProdIdGuid'])
        ddl = (ROOT / 'schema.sql').read_text(encoding='utf-8').strip()
        self.assertEqual(database['SQLScript'], ddl)
        self.assertEqual(re.findall(r'CREATE TABLE \[(\w+)\]', ddl), ['NestHousehold', 'NestMember'])
        self.assertNotRegex(ddl, r'(?i)\b(INSERT|MERGE|UPDATE|DELETE|DROP)\b')

    def test_graph_matches_declared_proxy_permissions_and_has_no_assistant_route(self):
        manifest = json.loads((APP / 'template.json').read_text(encoding='utf-8'))
        self.assertEqual(manifest['id'], 'nest')
        catalog = APP.parent / 'apps.json'
        if catalog.exists():  # A downloaded standalone starter has no catalog.
            apps = json.loads(catalog.read_text(encoding='utf-8'))['apps']
            self.assertEqual([app for app in apps if app['id'] == 'nest'], [manifest])
        self.assertEqual(manifest['environments'], ['sandbox'])
        self.assertIn('idp', manifest['requirements'])
        workflows = manifest['workflows']
        self.assertEqual(workflows['projectPath'], 'nest')
        self.assertEqual(workflows['file'], '.template/workflow-template.json')
        self.assertEqual(workflows['schema'], '.template/schema.sql')
        self.assertFalse(workflows.get('sampleData'))
        self.assertTrue(manifest['workflowAccess']['useApiProxy'])
        permissions = manifest['workflowAccess']['permissions']
        self.assertCountEqual([p['route'] for p in permissions], METHODS.keys())
        self.assertCountEqual([e['Route'] for e in GRAPH['Endpoints']], METHODS.keys())
        self.assertEqual(len(GRAPH['Nodes']), 12)
        for endpoint in GRAPH['Endpoints']:
            route = endpoint['Route']
            policy, = [p for p in permissions if p['route'] == route]
            self.assertEqual(endpoint['RequestType'], METHODS[route])
            for key in ('AllowAnonymous', 'RunOnSchedule', 'EnableCache', 'EnableLogging'):
                self.assertFalse(endpoint[key])
            self.assertTrue(endpoint['MaskData'])
            self.assertFalse(policy['public'] or policy['scheduled'])
            self.assertCountEqual(policy['roles'], ('User', 'Contributor', 'Admin'))
            nodes = {n['Id']: n for n in GRAPH['Nodes'] if n['EndpointId'] == endpoint['Id']}
            entry = nodes[endpoint['NodeId']]
            self.assertEqual(entry['IdpOuputType'], 1)
            self.assertFalse(entry['IdpAuthorizeAllowAnonymous'])
            self.assertEqual(entry['IdpAuthorizePermission'], policy['key'])
            self.assertEqual(policy['key'], 'apps.nest.' + route)
            edge = endpoint['NodeId']
            for name, kind in (('IdpAuth', 9), ('NestInput', 1), ('NestRecords', 5), ('NestResult', 1)):
                node = nodes.pop(edge)
                self.assertEqual((node['Name'], node['NodeType']), (name, kind))
                edge = node['NodeId']
                if kind == 5:
                    self.assertEqual(node['FileId'], GRAPH['Databases'][0]['FileId'])
                    self.assertIsNone(node['FileProdId'])
                    self.assertEqual(re.findall(r'\$\{([^}]+)\}', node['MainScript']), ['NestInput'])
                    self.assertIn('[NestMember]', node['MainScript'])
            self.assertIsNone(edge)
            self.assertFalse(nodes)

    def test_numeric_actor_and_sandbox_context_required(self):
        for route, body in {'state': None, 'household': dict(action='leave', householdId=HOME),
                            'save': dict(householdId=HOME, version=1, plan=plan()),
                            'agenda': dict(day='2028-02-29'),
                            'suggest': dict(day='2028-02-29', time='18:30', title='Practice')}.items():
            with self.subTest(route=route):
                self.assertEqual(prepare(route, body)['uid'], 42)
                for invalid in (dict(actor=''), dict(actor='-1'), dict(actor='42.0'),
                                dict(actor=str(2**63)), dict(environment='prod'),
                                dict(available=False), dict(queryKeys=['uid'])):
                    self.assertEqual(prepare(route, body, **invalid), {'error': 'invalid'})
                forged = dict(body or {}, uid=9)
                self.assertEqual(prepare(route, forged), {'error': 'invalid'})

    def test_household_save_and_stale_revision_shape(self):
        home = plan()
        self.assertEqual(prepare('household', dict(action='create', name='QA', plan=home))['plan'], home)
        self.assertEqual(prepare('household', raw='{"action":"leave","action":"join"}'), {'error': 'invalid'})
        home['events'].append(dict(id='event', who='a', title="Alex's practice", kind='event',
                                   day='2028-02-29', time='18:30', place='', done=False))
        request = dict(householdId=HOME, version=7, plan=home)
        self.assertEqual(prepare('save', request), dict(request, uid=42))
        for version in (0, True, '7'):
            self.assertEqual(prepare('save', dict(request, version=version)), {'error': 'invalid'})
        home['events'][0]['who'] = 'missing'
        self.assertEqual(prepare('save', request), {'error': 'invalid'})
        self.assertEqual(respond('save', error='conflict'), {'ok': False, 'error': 'conflict'})

    def test_result_discloses_invites_only_to_owner(self):
        row = dict(plan=json.dumps(plan()), name='QA', version=4, householdId=HOME,
                   memberCount=2, actorKey='fictional', inviteCode='sample', inviteToken='test')
        member = respond('household', owner=0, **row)
        self.assertIsNone(member['household']['inviteCode'])
        self.assertNotIn('inviteToken', member)
        self.assertEqual(respond('household', owner=1, **row)['inviteToken'], 'test')
        self.assertNotIn('inviteToken', respond('state', owner=1, **row))
        self.assertEqual(respond('state', plan=None), {'ok': True, 'household': None})

    def test_unbound_examples_are_review_only_and_read_only(self):
        suggestion = dict(day='2028-02-29', title='Practice', time='18:30')
        self.assertFalse(prepare('suggest', suggestion)['item']['done'])
        self.assertEqual(prepare('suggest', dict(suggestion, done=True)), {'error': 'invalid'})
        self.assertEqual(respond('suggest', status='pending'), {'ok': True, 'status': 'pending'})
        self.assertIn('append $.pending', code('suggest', 'NestRecords'))
        self.assertNotIn('append $.events', code('suggest', 'NestRecords'))
        self.assertEqual(prepare('agenda', dict(day='2028-02-29', through='2028-03-07')), {'error': 'invalid'})
        self.assertNotRegex(code('agenda', 'NestRecords'), r'(?i)\b(UPDATE|DELETE|MERGE)\b|INSERT INTO \[')
        self.assertEqual(respond('agenda', revision='a'*64, events='[]')['events'], [])


if __name__ == '__main__':
    unittest.main()
