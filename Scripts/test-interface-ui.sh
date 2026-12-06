#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
simulator_id=${1:?Provide a simulator UDID}
package_args=()
if [[ -n "${ANIMEBOX_SWIFT_PACKAGES_DIR:-}" ]]; then
    package_args=(-clonedSourcePackagesDirPath "$ANIMEBOX_SWIFT_PACKAGES_DIR")
fi
test_root=$(mktemp -d "${TMPDIR:-/tmp}/animebox-interface-ui.XXXXXX")
python3 - "$test_root" <<'PY'
from pathlib import Path
import shutil,sys
root=Path(sys.argv[1])
for name in ['AnimeBox',]:
    shutil.copytree(name,root/name,ignore=shutil.ignore_patterns('.build','build','.swiftpm','__pycache__'))
shutil.copyfile('project.yml',root/'project.yml')
shutil.copyfile('Scripts/InterfaceUI/InterfaceFixture.swift',root/'AnimeBox/InterfaceFixture.swift')
(root/'InterfaceUITests').mkdir()
shutil.copyfile('Scripts/InterfaceUI/InterfaceUITests.swift',root/'InterfaceUITests/InterfaceUITests.swift')
p=root/'project.yml';s=p.read_text().replace('PRODUCT_BUNDLE_IDENTIFIER: com.alilui.animebox\n','PRODUCT_BUNDLE_IDENTIFIER: com.alilui.animebox.interface.fixture\n').replace('        - AnimeBoxTests','        - InterfaceUITests')
s=s[:s.index('  AnimeBoxTests:')]+'''  InterfaceUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [InterfaceUITests]
    dependencies:
      - target: AnimeBox
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.alilui.animebox.interface.uitests
        GENERATE_INFOPLIST_FILE: YES
''';p.write_text(s)
p=root/'AnimeBox/AnimeBoxApp.swift';s=p.read_text();a=s.index('        WindowGroup {');b=s.index('\n    }\n}',a)
s=s[:a]+'        WindowGroup { InterfaceFixture() }'+s[b:];p.write_text(s)
PY
cd "$test_root"
xcodegen generate
printf 'Interface test artifacts: %s\n' "$test_root"
xcodebuild test -jobs 2 -project AnimeBox.xcodeproj -scheme AnimeBox -destination "platform=iOS Simulator,id=$simulator_id" -parallel-testing-enabled NO -derivedDataPath DerivedData -resultBundlePath Interface.xcresult -skipPackagePluginValidation "${package_args[@]}" -only-testing:InterfaceUITests
