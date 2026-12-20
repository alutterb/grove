"""Run in a separate Blender background process on a trusted Grove export."""
from pathlib import Path
import hashlib
import json
import math
import struct
import sys
import tempfile
import zipfile

import bpy


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read_document(data):
    magic, version, size, n, kind = struct.unpack_from('<5I', data)
    assert (magic, version, size, kind) == (0x46546C67, 2, len(data), 0x4E4F534A)
    doc = json.loads(data[20:20+n])
    assert struct.unpack_from('<II', data, 20+n) == (len(data)-28-n, 0x004E4942)
    assert len(doc['buffers']) == 1 and 'uri' not in doc['buffers'][0]
    assert len(doc['meshes']) == len(doc['nodes']) == 1
    assert not doc.get('extensionsUsed')
    payload = data[28+n:]
    assert len(payload) == doc['buffers'][0]['byteLength']
    for image in doc.get('images', []):
        assert 'uri' not in image and image['mimeType'] == 'image/png'
        view = doc['bufferViews'][image['bufferView']]
        at = view['byteOffset']
        assert payload[at:at+8] == b'\x89PNG\r\n\x1a\n'
        assert at % 4 == 0 and at + view['byteLength'] <= len(payload)
    return doc, payload


def verify_layers(mesh, doc):
    channels = set()
    mapped = 0
    assert len(mesh.materials) == len(doc['materials'])
    for source, material in zip(doc['materials'], mesh.materials):
        nodes = list(material.node_tree.nodes)
        images = [n.image for n in nodes if n.type == 'TEX_IMAGE']
        pbr = source['pbrMetallicRoughness']
        if 'baseColorTexture' not in pbr:
            assert not images
            continue
        ids = [pbr['baseColorTexture']['index'], source['normalTexture']['index'],
               pbr['metallicRoughnessTexture']['index']]
        assert ids[2] == source['occlusionTexture']['index'] and len(set(ids)) == 3
        assert len(set(images)) == 3
        for index in ids:
            item = doc['images'][doc['textures'][index]['source']]
            tex = next(image for image in images if image.name == item['name'])
            assert tex.size[0] > 0 and tex.size[1] > 0
            assert tex.colorspace_settings.name == ('sRGB' if index == ids[0] else 'Non-Color')
            channels.add(index)
        normal = next(n for n in nodes if n.type == 'NORMAL_MAP')
        assert abs(normal.inputs['Strength'].default_value - source['normalTexture']['scale']) < 1e-5
        assert normal.inputs['Color'].is_linked
        shader = next(n for n in nodes if n.type == 'BSDF_PRINCIPLED')
        for name in ['Base Color', 'Metallic', 'Roughness', 'Normal']:
            assert shader.inputs[name].is_linked, name
        mapped += 1
    assert len(channels) == len(doc.get('images', []))
    return mapped, len(channels)


def verify_frame(mesh, doc, payload):
    primitives = doc['meshes'][0]['primitives']
    if not any('TANGENT' in p['attributes'] for p in primitives):
        return 0
    mesh.calc_tangents()
    count = 0
    for index, primitive in enumerate(primitives):
        attr = doc['accessors'][primitive['attributes']['TANGENT']]
        assert attr['type'] == 'VEC4' and attr['componentType'] == 5126
        offset = doc['bufferViews'][attr['bufferView']]['byteOffset']
        frame = list(struct.iter_unpack('<4f', payload[offset:offset+16*attr['count']]))
        elems = doc['accessors'][primitive['indices']]
        start = doc['bufferViews'][elems['bufferView']]['byteOffset']
        indices = struct.unpack_from(f"<{elems['count']}I", payload, start)
        # Blender reconstructs its +Y frame from imported UVs. Compare it
        # with the supplied glTF frame after Blender's Y-up to Z-up rotation.
        loops = [mesh.loops[k] for poly in mesh.polygons if poly.material_index == index for k in poly.loop_indices]
        assert len(indices) == len(loops)
        for loop, vertex in zip(loops, indices):
            x, y, z, sign = frame[vertex]
            assert abs(x*x+y*y+z*z-1) < 1e-4 and sign in (-1, 1)
            assert loop.bitangent_sign == sign
            assert loop.tangent[0]*x - loop.tangent[1]*z + loop.tangent[2]*y > 0.995
            count += 1
    return count


def verify_collision(obj, doc, recipe):
    shell = doc['nodes'][0].get('extras', {}).get('grove_collision')
    if 'collision' not in recipe:
        assert not shell and 'grove_collision' not in obj
        return 0
    imported = obj['grove_collision']
    assert shell['mode'] == imported['mode'] == 'fitted'
    assert shell['version'] == imported['version'] == 1
    assert shell['winding'] == imported['winding'] == 'CCW'
    assert shell['level'] == imported['level'] == recipe['collision']['level']
    coords, indices = list(imported['positions']), list(imported['indices'])
    assert indices == shell['indices'] and len(coords) == len(shell['positions'])
    assert coords and indices and len(coords) % 3 == len(indices) % 3 == 0
    assert min(indices) >= 0 and max(indices) < len(coords)//3
    assert all(math.isfinite(x) and abs(x-y) < 1e-5 for x, y in zip(coords, shell['positions']))
    return len(indices)//3


def verify_one(entry, data, file):
    assert sha(data) == entry['sha256'] and len(data) == entry['bytes']
    doc, payload = read_document(data)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    file.write_bytes(data)
    assert bpy.ops.import_scene.gltf(filepath=str(file)) == {'FINISHED'}
    assert len(bpy.context.scene.objects) == 1
    obj = next(iter(bpy.context.scene.objects))
    mesh = obj.data
    assert obj.type == 'MESH' and len(mesh.polygons) == entry['triangles']
    assert len(mesh.uv_layers) == len(mesh.color_attributes) == 1
    assert all(math.isfinite(t) for x in mesh.uv_layers[0].data for t in x.uv)
    assert all(math.isfinite(t) and 0 <= t <= 1.0001 for x in mesh.color_attributes[0].data for t in x.color)
    mesh.calc_loop_triangles()
    assert all(t.area > 0 and all(math.isfinite(x) for x in t.normal) for t in mesh.loop_triangles)
    x, y, z = entry['recipe']['size']
    assert all(abs(a-b) < 1e-4 for a, b in zip(obj.dimensions, (x, z, y)))
    mapped, images = verify_layers(mesh, doc)
    corners = verify_frame(mesh, doc, payload)
    collision = verify_collision(obj, doc, entry['recipe'])
    return dict(path=entry['path'], sha256=entry['sha256'], triangles=entry['triangles'],
                surfaces=len(mesh.materials), textured=mapped, images=images,
                tangent_corners=corners, collision_triangles=collision)


def main():
    assert bpy.app.background and __debug__
    archive, output = map(Path, sys.argv[sys.argv.index('--')+1:])
    results = []
    with tempfile.TemporaryDirectory() as td, zipfile.ZipFile(archive) as package:
        assert sum(x.file_size for x in package.infolist()) <= 512*1024*1024
        manifest = json.loads(package.read('manifest.json'))
        assert manifest['format'] == 'grove.atelier/1' and manifest['files']
        for entry in manifest['files']:
            assert package.getinfo(entry['path']).file_size <= 16*1024*1024
            results.append(verify_one(entry, package.read(entry['path']), Path(td)/'model.glb'))
    keys = ['triangles', 'surfaces', 'textured', 'images', 'tangent_corners', 'collision_triangles']
    totals = {'total_'+key: sum(x[key] for x in results) for key in keys}
    report = dict(passed=True, version=bpy.app.version_string,
                  source_sha256=sha(archive.read_bytes()), probe_sha256=sha(Path(__file__).read_bytes()),
                  files=[x['sha256'] for x in results], count=len(results), results=results, **totals)
    with output.open('x', encoding='utf-8') as f:
        json.dump(report, f, indent=2, ensure_ascii=False)
        f.write('\n')
    print('PORTABLE_BLENDER', len(results), 'models', json.dumps(totals))


if __name__ == '__main__':
    main()
