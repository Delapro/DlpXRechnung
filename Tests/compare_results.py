"""Compare parsed XML (prefixes, attribute ordering and indentation are immaterial)."""
import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET


def shape(element):
    # Preserve text of leaf elements, including payment-term line breaks.
    text = element.text or ''
    if len(element) and not text.strip():
        text = ''
    return (element.tag, sorted(element.attrib.items()), text,
            [(shape(child), child.tail if child.tail and child.tail.strip() else '') for child in element])


def compare(a, b):
    left = json.loads((a / 'manifest.json').read_text(encoding='utf-8'))
    right = json.loads((b / 'manifest.json').read_text(encoding='utf-8'))
    assert left == right and left, 'Fixture manifests differ or are empty'
    for case in left:
        name = case['file']
        assert shape(ET.parse(a / name).getroot()) == shape(ET.parse(b / name).getroot()), f'XML differs: {name}'
    print(f'{len(left)} XML documents match across platforms')


if __name__ == '__main__':
    compare(Path(sys.argv[1]), Path(sys.argv[2]))
