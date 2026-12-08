#!/usr/bin/env bash
# PLAYBACK_FIXTURE_PYTHON=/path/to/venv/bin/python Scripts/test-playback-ui.sh SIMULATOR_UDID
set -euo pipefail
cd "$(dirname "$0")/.."
simulator_id=${1:?Provide a simulator UDID}
package_args=()
if [[ -n "${ANIMEBOX_SWIFT_PACKAGES_DIR:-}" ]]; then
    package_args=(-clonedSourcePackagesDirPath "$ANIMEBOX_SWIFT_PACKAGES_DIR")
fi
fixture_python=${PLAYBACK_FIXTURE_PYTHON:-python3}
test_root=$(mktemp -d "${TMPDIR:-/tmp}/animebox-playback-ui.XXXXXX")
fixture_pid=''
cleanup() {
    if [[ -n "$fixture_pid" ]]; then
        kill -INT "$fixture_pid" 2>/dev/null || true
        wait "$fixture_pid" 2>/dev/null || true
    fi
    if [[ -n "${PLAYBACK_UI_ARTIFACTS_DIR:-}" && -d "$test_root/Playback.xcresult" ]]; then
        mkdir -p "$PLAYBACK_UI_ARTIFACTS_DIR"
        xcrun xcresulttool export attachments --path "$test_root/Playback.xcresult" --output-path "$PLAYBACK_UI_ARTIFACTS_DIR" || true
    fi
    # Retain the disposable source copy and results for review.
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
"$fixture_python" - "$test_root" <<'PY'
from pathlib import Path
import shutil,sys
root=Path(sys.argv[1])
for name in ['AnimeBox','AnimeBoxTests','Companion']:
    shutil.copytree(name,root/name,ignore=shutil.ignore_patterns('.build','build','.swiftpm','__pycache__','graphify-out'))
shutil.copyfile('project.yml',root/'project.yml')
shutil.copyfile('Scripts/PlaybackUI/PlaybackFixture.swift',root/'AnimeBox/PlaybackFixture.swift')
(root/'PlaybackUITests').mkdir()
shutil.copyfile('Scripts/PlaybackUI/PlaybackUITests.swift',root/'PlaybackUITests/PlaybackUITests.swift')
p=root/'project.yml';s=p.read_text().replace('PRODUCT_BUNDLE_IDENTIFIER: com.alilui.animebox\n','PRODUCT_BUNDLE_IDENTIFIER: com.alilui.animebox.playback.fixture\n').replace('        - AnimeBoxTests\n','        - AnimeBoxTests\n        - PlaybackUITests\n')
s+='''
  PlaybackUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [PlaybackUITests]
    dependencies:
      - target: AnimeBox
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.alilui.animebox.playback.uitests
        GENERATE_INFOPLIST_FILE: YES
''';p.write_text(s)
# Only the disposable fixture accepts its loopback HTTP media and injects subtitle responses.
p=root/'AnimeBox/Networking/PlaybackSources.swift'
s=p.read_text().replace('url.scheme == "https", url.host != nil, seen.insert',
                        '(url.scheme == "https" || url.host == "127.0.0.1"), url.host != nil, seen.insert')
p.write_text(s)
p=root/'AnimeBox/Features/Detail/AnimeDetailView.swift'
s=p.read_text().replace('StateObject private var tracks = PlaybackTracks()', 'StateObject private var tracks = PlaybackTracks(subtitleSession: PlaybackFixture.session())')
p.write_text(s)
p=root/'AnimeBox/AnimeBoxApp.swift';s=p.read_text();a=s.index('        WindowGroup {');b=s.index('\n    }\n}',a)
s=s[:a]+'        WindowGroup { PlaybackFixture() }'+s[b:];p.write_text(s)
PY
# A preceding XCTest run can print its result before its fixture releases the ports.
for ((attempt=0; attempt<15; attempt++)); do
    if ! lsof -nP -iTCP:47990 -iTCP:47993 -sTCP:LISTEN >/dev/null 2>&1; then break; fi
    sleep 1
done
"$fixture_python" -c 'import runpy,signal,sys;sys.path.insert(0,"Companion");signal.signal(signal.SIGINT,signal.default_int_handler);runpy.run_path("Companion/integration_fixture.py",run_name="__main__")' --tracks-ui > "$test_root/fixture.log" 2>&1 &
fixture_pid=$!
for ((attempt=0; attempt<30; attempt++)); do
    if rg -q 'Local simulator fixture ready' "$test_root/fixture.log"; then break; fi
    if ! kill -0 "$fixture_pid" 2>/dev/null; then cat "$test_root/fixture.log"; exit 1; fi
    sleep 1
done
cd "$test_root"
xcodegen generate
printf 'Playback test artifacts: %s\n' "$test_root"
xcodebuild test -jobs 2 -project AnimeBox.xcodeproj -scheme AnimeBox -destination "platform=iOS Simulator,id=$simulator_id" -parallel-testing-enabled NO -derivedDataPath DerivedData -resultBundlePath Playback.xcresult -skipPackagePluginValidation "${package_args[@]}" "-only-testing:${PLAYBACK_UI_TEST:-PlaybackUITests}"
