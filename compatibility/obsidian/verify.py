#!/usr/bin/env python3
"""Validate ranked source evidence, run implemented slice checks and report pending contracts."""
import argparse
import csv
import json
import os
import re
import subprocess
import tempfile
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
        with tempfile.TemporaryDirectory() as work:
            work = Path(work)
            demo = ROOT/'apps/apple/Demo'

            def build(name, sources):
                binary = work/name
                subprocess.run(['swiftc','-O','-swift-version','6',*map(str,sources),'-o',str(binary)],check=True)
                return binary

            def model_source(name):
                # Build the same production model used by the app; the GUI in the second
                # half of the file owns an app session and is exercised by the Mac GUI test.
                marker = f'struct {name}: View {{'
                text = (demo/f'{name}.swift').read_text()
                model, separator, _ = text.partition(marker)
                assert separator, f'Update the model/UI boundary for {name}'
                output = work/f'{name}Model.swift'
                output.write_text(model.replace('import SwiftUI', 'import Foundation'))
                return output

            queries = {'templater-obsidian','dataview'}
            drawing = 'obsidian-excalidraw-plugin'
            mindmap = 'obsidian-mind-map'
            features = {
                'copilot': ('VaultCopilotCheck', ['AssistantEngine','VaultCopilot']),
                'obsidian-git': ('VaultGitHistoryCheck', ['VaultGitHistory']),
                'table-editor-obsidian': ('AdvancedTablesCheck', ['AdvancedTables']),
                'calendar': ('DailyNotesCalendarCheck', ['DailyNotesCalendar']),
                'tasknotes': ('TaskNotesCheck', ['TaskNotes']),
                'realclaudian': ('ClaudianCheck', ['AssistantEngine', 'ClaudianScope']),
                'obsidian-style-settings': ('StyleSettingsCheck', ['StyleSettings','NoteTheme']),
                'obsidian-kanban': ('KanbanCheck', ['Kanban']),
            }
            basic = sorted(set(implemented) - queries - {drawing, mindmap} - features.keys())
            if basic:
                binary = build('NativePortChecks',[demo/'PluginNoteInsights.swift',
                               demo/'PluginWritingActions.swift',SUBPROJECT/'tests/NativePortChecks.swift'])
                result = subprocess.run([str(binary),*basic],check=True,text=True,capture_output=True)
                assert {s[5:] for s in result.stdout.splitlines() if s.startswith('PASS ')} == set(basic)
                print(result.stdout.strip(), flush=True)
            if drawing in implemented:
                bundle = work/'Aether.app'
                bridge = work/'velin'
                frameworks = bundle/'Contents/Frameworks'
                sdk = os.environ.get("AETHER_MAC_SDK")
                if not sdk:
                    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
                    clt_sdk = Path("/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
                    if clt_sdk.is_dir() and "CommandLineTools" in sdk:
                        sdk = str(clt_sdk)
                subprocess.run([str(ROOT/'scripts/build_velin_linked.sh'),str(bundle),str(bridge)],
                               env={**os.environ, 'AETHER_MAC_SDK': sdk},check=True)
                binary = work/'ExcalidrawImportCheck'
                subprocess.run(['swiftc','-swift-version','6','-O','-sdk',sdk,'-I',str(bridge),'-L',str(frameworks),
                                '-lVelinLinked','-Xlinker','-rpath','-Xlinker',str(frameworks),
                                str(demo/'NoteFiles.swift'),str(demo/'VaultMarkdown.swift'),str(demo/'VelinBoard.swift'),
                                str(demo/'Tests/ExcalidrawImportCheck.swift'),'-o',str(binary)],check=True)
                subprocess.run([str(binary)],check=True)
                print(f'PASS {drawing}',flush=True)
            shared = [demo/'NoteFiles.swift',demo/'VaultMarkdown.swift']
            for plugin, (harness, modules) in features.items():
                if plugin not in implemented:
                    continue
                binary = build(harness, [*shared, *(demo/f'{name}.swift' for name in modules),
                                         SUBPROJECT/'tests'/f'{harness}.swift'])
                model_folder = os.environ.get('AETHER_TEST_MODEL_DIR') if plugin in ('copilot','realclaudian') else None
                subprocess.run([str(binary), *([model_folder] if model_folder else [])], check=True)
            if mindmap in implemented:
                binary = build('MindMapPortCheck', [*shared, demo/'PluginNoteInsights.swift',
                               demo/'MindMapPort.swift', SUBPROJECT/'tests/MindMapPortCheck.swift'])
                subprocess.run([str(binary)], check=True)
            if queries.intersection(implemented):
                binary = build('VaultExtensionsCheck',[*shared, model_source('VaultExtensions'),
                               demo/'Tests/VaultExtensionsCheck.swift'])
                subprocess.run([str(binary)],check=True)
                print('PASS Templater and Dataview native integration fixtures',flush=True)
            if 'obsidian-tasks-plugin' in implemented:
                binary = build('VaultTaskPortCheck',[*shared, model_source('VaultTasks'),
                               SUBPROJECT/'tests/VaultTaskPortCheck.swift'])
                subprocess.run([str(binary)],check=True)
    pending = [p for p in records if p['port_state'] == 'pending']
    if args.plugin and pending:
        p = pending[0]
        print(f"PENDING {p['name']}\nFixture action: {p['contract']}\nExpected: {p['expected']}")
        return 2
    print(f"{len(directory)} ranked records validated; {len(implemented)} native capability checks passed; {len(pending)} pending within selection.")
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
