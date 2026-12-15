#!/usr/bin/env python3
"""Validate ranked source evidence, run implemented slice checks and report pending contracts."""
import argparse
import csv
import json
import os
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SUBPROJECT = ROOT / 'compatibility' / 'obsidian'


def validated_records():
    directory = json.loads((SUBPROJECT / 'ports.json').read_text())['plugins']
    assert len(directory) == len({p['id'] for p in directory}) == 200
    assert list(range(1,201)) == [p['rank'] for p in directory]
    assert directory == sorted(directory, key=lambda p: (-p['downloads'], p['id']))
    for p in directory:
        assert re.fullmatch('[0-9a-f]{40}', p['commit'])
        assert p['commit'] in p['source_url'] and p['commit'] in p['license_url']
        assert p['contract'] and p['expected'] and p['reuse_route']
    bundled = ROOT / 'apps/apple/Demo/Resources/Obsidian/top-200.json'
    for a,b in zip(directory, json.loads(bundled.read_text()),strict=True):
        assert all(a[key] == value for key, value in b.items())
        assert bool(b.get('action')) == (a['port_state'] == 'native-subset')
    with (SUBPROJECT/'top-200.csv').open(newline='') as stream:
        rows = list(csv.DictReader(stream))
    for native, exported in zip(directory, rows, strict=True):
        assert all(str(native[key]) == exported[key] for key in ('id','rank','downloads','name','commit','status','contract','expected'))
    with (SUBPROJECT/'source-receipts.csv').open(newline='') as stream:
        receipts = {entry['id']: entry for entry in csv.DictReader(stream)}
    for item in directory:
        receipt = receipts[item['id']]
        assert receipt['commit'] == item['commit']
        if receipt['archive']:
            assert int(receipt['bytes']) > 0 and re.fullmatch('[0-9a-f]{64}', receipt['sha256'])
    return directory


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('plugin', nargs='?', help='Run one ranked plugin contract')
    args = parser.parse_args()
    directory = validated_records()
    if args.plugin:
        records = [r for r in directory if r['id'] == args.plugin]
        if not records: parser.error(f'Unknown ranked plugin {args.plugin}')
    else:
        records = directory
    implemented = [p['id'] for p in records if p['port_state'] == 'native-subset']
    if implemented:
        # Use the same generated SDK, Velin library and Swift sources as the Mac
        # notebook. Old per-plugin source lists silently missed new dependencies.
        features = {
            'templater-obsidian': 'VaultExtensionsCheck', 'dataview': 'VaultExtensionsCheck',
            'obsidian-excalidraw-plugin': 'ExcalidrawImportCheck',
            'obsidian-mind-map': 'MindMapPortCheck', 'obsidian-tasks-plugin': 'VaultTaskPortCheck',
            'copilot': 'VaultCopilotCheck', 'obsidian-git': 'VaultGitHistoryCheck',
            'table-editor-obsidian': 'AdvancedTablesCheck', 'calendar': 'DailyNotesCalendarCheck',
            'tasknotes': 'TaskNotesCheck', 'realclaudian': 'ClaudianCheck',
            'obsidian-style-settings': 'StyleSettingsCheck', 'obsidian-kanban': 'KanbanCheck',
            'remotely-save': 'NotebookComparisonCheck',
            'quickadd': 'HomeActionsCheck',
            'obsidian-icon-folder': 'EmblemCheck',
            'editing-toolbar': 'OutlineAndToolbarCheck',
            'omnisearch': 'ImportedSearchCheck',
            'obsidian-importer': 'ImportedSearchCheck',
            'obsidian-minimal-settings': 'OutlineAndToolbarCheck',
            'obsidian-outliner': 'OutlineAndToolbarCheck',
            'homepage': 'HomeActionsCheck',
            'obsidian-linter': 'OutlineAndToolbarCheck',
            'smart-connections': 'StudyConnectionsCheck',
            'recent-files-obsidian': 'HomeActionsCheck',
        }
        selected = {features.get(name, 'NativePortChecks') for name in implemented}
        basic = sorted(set(implemented) - features.keys())
        if 'obsidian-tasks-plugin' in implemented:
            basic.append('obsidian-tasks-plugin')
            selected.add('NativePortChecks')
        environment = dict(os.environ, AETHER_CHECK_PATTERN='^(' + '|'.join(sorted(selected)) + ')$',
                           AETHER_PORT_IDS=' '.join(basic))
        result = subprocess.run([str(ROOT/'scripts/test_mac_notes.sh'), '--no-models'],
                                cwd=ROOT, env=environment, stdout=subprocess.PIPE, text=True)
        print(result.stdout, end='', flush=True)
        result.check_returncode()
        lines = result.stdout.splitlines()
        assert selected == {s[9:] for s in lines if s.startswith('Checking ')}
        assert all(f'PASS {plugin}' in lines for plugin in basic)
        assert not any(s.startswith('Compiled ') for s in lines), 'A requested check did not run'
    pending = [p for p in records if p['port_state'] == 'pending']
    if args.plugin and pending:
        p = pending[0]
        print(f"PENDING {p['name']}\nFixture action: {p['contract']}\nExpected: {p['expected']}")
        return 2
    print(f"{len(directory)} ranked records validated; {len(implemented)} native capability checks passed; {len(pending)} pending within selection.")
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
