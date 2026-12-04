"""Windows 可运行的编辑器覆盖/保护检查；不替代 Swift XCTest。"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def check():
    count = 0
    schema = (ROOT / 'App/Models/TemplateEditorSchema.swift').read_text(encoding='utf-8')
    field_keys = set(re.findall(r'field\("([a-z_]+)",', schema))
    node_block = schema.split('static let nodeFields:', 1)[1].split('static let segmentFields', 1)[0]
    processors = set(re.findall(r'"([a-z_]+)":\s*\[', node_block))
    assert len(processors) == 17, processors
    count += 1
    structural = {'processor_name', 'blocks', 'text_segments'}
    builtin_keys = set()

    def node(value):
        nonlocal count
        assert value['processor_name'] in processors, value['processor_name']
        assert set(value) <= field_keys | structural, set(value) - field_keys - structural
        builtin_keys.update(set(value) - structural)
        for block in value.get('blocks', {}).values():
            node(block)
        for segment in value.get('text_segments', []):
            assert set(segment) <= {'text', 'font_path', 'color', 'is_bold', 'trim'}, segment
            count += 1
        count += 1

    for path in (ROOT / 'App/Resources/Templates').glob('*.json'):
        for item in json.loads(path.read_text(encoding='utf-8'))['nodes']:
            node(item)

    model = (ROOT / 'App/Models/Template.swift').read_text(encoding='utf-8')
    node_model = model.split('struct RenderNode:', 1)[1].split('struct TemplateDocument:', 1)[0]
    properties = re.findall(r'var (\w+):', node_model)
    property_keys = {re.sub(r'(?<!^)(?=[A-Z])', '_', key).lower() for key in properties}
    assert property_keys == field_keys | structural, (property_keys - field_keys - structural, field_keys - property_keys)
    count += 1

    for folder, declaration in [('fonts', 'fonts'), ('logos', 'logos')]:
        region = schema.split('static let ' + declaration + ' =', 1)[1].split(']', 1)[0]
        options = set(re.findall(r'"([^"]+)"', region))
        actual = {path.name for path in (ROOT / 'reference/semi-utils-main/config' / folder).iterdir() if path.is_file()}
        if folder == 'fonts':
            assert actual <= options
            assert options - actual == {'SpecialAlphabets P04 Regular.otf'}
        else:
            assert actual == options
        count += 1

    protected = json.loads((ROOT / 'Tests/Fixtures/editor-rendering-baseline.json').read_text(encoding='utf-8'))
    migration = json.loads((ROOT / 'Tests/Fixtures/desktop-migration.json').read_text(encoding='utf-8'))
    review = json.loads((ROOT / 'Tests/Fixtures/review-fixes.json').read_text(encoding='utf-8'))
    assert set(review['changes']) == {'App/Models/PhotoMetadata.swift', 'App/Models/BuiltinTemplateMigration.swift',
                                     'App/Views/ContentView.swift'}
    assert set(review['added_runtime_files']) == {'App/Models/TemplateJSONNumber.swift'}

    def reviewed_hash(relative, expected):
        if relative in review['changes']:
            change = review['changes'][relative]
            assert change['before'] == expected and change['reason'], relative
            return change['after']
        return expected

    allowed = {'App/Rendering/PipelineRenderer.swift', 'App/Rendering/TextRenderer.swift',
               'App/Models/Template.swift', 'App/Models/PhotoMetadata.swift',
               'App/Resources/Templates/standard.json', 'App/Resources/Templates/standard_shadow.json'}
    assert set(migration['changes']) == allowed
    for relative, expected in protected.items():
        data = (ROOT / relative).read_bytes().replace(b'\r\n', b'\n')
        if relative in migration['changes']:
            change = migration['changes'][relative]
            assert change['before'] == expected and change['reason']
            expected = change['after']
        assert hashlib.sha256(data).hexdigest() == reviewed_hash(relative, expected), relative
        count += 1

    store = (ROOT / 'App/Models/TemplateStore.swift').read_text(encoding='utf-8')
    assert 'try data.write(to: url, options: .atomic)' in store
    assert 'try document.encoded().write' not in store
    count += 1
    for relative, expected in migration['added_runtime_files'].items():
        assert hashlib.sha256((ROOT / relative).read_bytes().replace(b'\r\n', b'\n')).hexdigest() == reviewed_hash(relative, expected), relative
        count += 1
    for relative, expected in review['added_runtime_files'].items():
        assert hashlib.sha256((ROOT / relative).read_bytes().replace(b'\r\n', b'\n')).hexdigest() == expected, relative
        count += 1
    print(f'PASS: {count} editor coverage / preservation checks; {len(builtin_keys)} builtin parameter keys, 17 processors, all resources mapped.')
    print('NOT RUN: Swift XCTest or Apple SDK type checking on Windows.')
    return count


if __name__ == '__main__':
    check()
