"""Build the Sandbox workflow template locally using only Python's standard library."""
import json
from pathlib import Path
import uuid


ROOT = Path(__file__).resolve().parent
ROUTES = {'state': 1, 'household': 2, 'save': 2}  # Cloudgate GET and POST
OPTIONAL = ('agenda', 'suggest')
# Fixed Cloudgate market types. Every project, database and graph reference below
# is instead a deterministic template-local placeholder, remapped during import.
STEPS = {
    'IdpAuth': (9, '9cc226c5-c784-4138-950e-dd85bb4d97be'),
    'NestInput': (1, 'c81329ef-5713-49ef-a634-80bf728472ad'),
    'NestRecords': (5, '072f563b-7186-4b0b-a463-b905d944e957'),
    'NestResult': (1, 'c81329ef-5713-49ef-a634-80bf728472ad'),
}


def ref(name):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, 'cloudgate-nest/v1/' + name))


def source(name):
    return (ROOT / name).read_text(encoding='utf-8').strip()


def scripts(route):
    """Render the three scripts. Optional examples have no route or auth binding."""
    if route not in ROUTES and route not in OPTIONAL:
        raise ValueError('Unknown route')
    folder = 'optional' if route in OPTIONAL else 'workers'
    checks = [source(f'{folder}/{route}.pyfrag')]
    if route in ('household', 'save'):
        checks.append(source('workers/plan.pyfrag'))
    checks.append(source('workers/input.pyfrag'))
    result = f'optional/{route}_result.pyfrag' if route in OPTIONAL else 'workers/home_result.pyfrag'
    return {
        'NestInput': '\n\n'.join(checks),
        'NestRecords': source(f'{folder}/{route}.sql'),
        'NestResult': f'route = {route!r}\n' + source(result),
    }


def bundle():
    project, file = ref('project'), ref('sandbox')
    database = dict(Id=ref('database'), Name='nest_sandbox', Type=3, SelfHosted=False,
                    ProjectId=project, Server='', Port=1433, FileId=file, FileProdIdGuid=None,
                    SQLScript=source('schema.sql'))
    endpoints, nodes = [], []
    for route, method in ROUTES.items():
        endpoint = ref(route)
        names = list(STEPS)
        ids = [ref(route + '/' + name) for name in names] + [None]
        code = scripts(route)
        endpoints.append(dict(
            Id=endpoint, Name='Nest · ' + route.title(), Route=route, ProjectId=project,
            UseBasicAuthentication=False, EndpointType=0, RequestType=method,
            RunOnSchedule=False, ScheduledSandbox=False, ScheduledProduction=False,
            AllowAnonymous=False, EnableLogging=False, MaskData=True, EnableCache=False,
            IsActive=True, IsAsync=False, IsPrivate=False, X=-260, Y=80, NodeId=ids[0]))
        for i, name in enumerate(names):
            kind, market = STEPS[name]
            node = dict(Id=ids[i], Name=name, NodeType=kind, NodeMarketId=market,
                        EndpointId=endpoint, NodeId=ids[i+1], Width=280, Height=240,
                        X=80+i*340, Y=80, MainScript=code.get(name))
            if name == 'IdpAuth':
                # Cloudgate's DTO spells this IdpOuputType. 1 returns the numeric user ID.
                node.update(IdpOuputType=1, IdpAuthorizeAllowAnonymous=False,
                            IdpAuthorizePermission='apps.nest.' + route)
            if name == 'NestRecords':
                node.update(FileId=file, FileProdId=None)
            nodes.append(node)
    template = dict(Endpoints=endpoints, Nodes=nodes, Keys=[], Databases=[database],
                    WebSockets=[], TestRequests=[], Snippets=[])
    return dict(Projects=[dict(Name='Nest', Path='nest', IsPrivate=False, Template=template)])


if __name__ == '__main__':
    target = ROOT / 'workflow-template.json'
    target.write_bytes((json.dumps(bundle(), indent=2) + '\n').encode('utf-8'))
    print('Generated workflow-template.json with 3 private Sandbox routes.')
