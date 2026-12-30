#!/bin/bash
# Checks Swift style. Pass --fix to format the code before checking.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# Only the paths that exist, so that the check also runs before any Swift code is added.
paths=()
for path in Package.swift Apps Sources Tests; do
    [[ -e $path ]] && paths+=("$path")
done
status=0
if [[ ${#paths[@]} -gt 0 ]]; then
    if [[ "${1:-}" == "--fix" ]]; then
        xcrun swift-format format --in-place --parallel --recursive "${paths[@]}" || exit 1
    fi
    xcrun swift-format lint --strict --parallel --recursive "${paths[@]}" || status=1
fi

# swift-format cannot check the language of comments.
if find ${paths[@]+"${paths[@]}"} scripts \( -name '*.swift' -o -name '*.sh' \) -type f -print0 |
    xargs -0 perl -CSD -ne 'my $start = $ARGV =~ /\.sh$/ ? qr{#} : qr{//|/\*};
        if (/$start.*\p{Han}/) { print "$ARGV:$.: comment must be in English\n"; $found = 1 }
        close ARGV if eof; END { exit($found ? 0 : 1) }'; then
    status=1
fi

# File layout and module boundaries, see docs/architecture.md and docs/code-style.md.
xcrun python3 scripts/check_structure.py || status=1

[[ $status == 0 ]] && echo "Lint passed."
exit $status
