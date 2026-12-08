"""Exercise the built editor's opt-in assembly mesh through native 3MF export."""
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
CAD = ROOT / 'workdir/flexscript/puppycad'


def verify():
    doc = json.loads((ROOT / 'tests/fixtures/assembly.pcad').read_text())
    part = doc['items'][0]
    assembly = doc['items'][-1]
    doc.update(items=[part, assembly], selectedPath=[1])
    nodes = part['data']['cad']['nodes']
    outline = next(n for n in nodes if n['type'] == 'sketchCornerRectangle')
    outline.pop('p0')
    outline.pop('p1')
    outline.update(type='sketchPrimitive', primitive=dict(
        id=outline['id'], type='circle', radius=3, center=dict(x=0, y=0), segments=32))
    data = assembly['data']
    data.update(mates=[], connectors=[], actuators=[], instances=[])
    for i in range(100):
        data['instances'].append(dict(
            id=f'cylinder-{i}', name=f'Cylinder {i}', partId=part['id'],
            transform=dict(translation=dict(x=12*(i%10), y=12*(i//10), z=0))))
    with TemporaryDirectory() as tmp:
        source = Path(tmp)/'cad.json'
        output = Path(tmp)/'result.3mf'
        source.write_text(json.dumps(doc))
        command = [CAD, '--export', source, output]
        default = subprocess.run(command, capture_output=True, text=True)
        assert default.returncode and '10000 triangles' in default.stderr, default.stderr
        data['meshBudget'] = 'large'
        source.write_text(json.dumps(doc))
        subprocess.run(command, check=True)
        with ZipFile(output) as archive:
            model = ET.fromstring(archive.read('3D/3dmodel.model'))
        objects = model.findall('.//{*}object')
        assert len(objects) == 100
        assert 10000 < len(model.findall('.//{*}triangle')) <= 30000
        for i, obj in enumerate(objects):
            assert obj.get('name') == f'Cylinder {i}'
            vertices = obj.findall('.//{*}vertex')
            for axis, center in [('x', 12*(i%10)), ('y', 12*(i//10))]:
                values = [float(v.get(axis)) for v in vertices]
                assert (min(values), max(values)) == (center-3, center+3)
    print('Large assembly exported 100 closed occurrences with their original bounds.')


if __name__ == '__main__':
    verify()
