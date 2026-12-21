#!/usr/bin/env bash
# End-to-end test against a throwaway git repo. Run: tests/test.sh
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"; C="$here/coord"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail=0; check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
git init -q "$t/repo"; mkdir -p "$t/repo/docs" "$t/repo/data"
printf '## D-001 first\n\n## D-007 seventh\n' > "$t/repo/docs/decision-log.md"
printf 'units:\n  - id: WRK-ship\n' > "$t/repo/data/units.yaml"
printf 'plot:\n  - note: the WRK-ship sails\n' > "$t/repo/data/plot.yaml"
git -C "$t/repo" add -A; git -C "$t/repo" -c user.email=t@t -c user.name=t commit -qm init
git -C "$t/repo" branch -q main-copy; git -C "$t/repo" checkout -qb feature
printf '## D-009 on a branch\n' >> "$t/repo/docs/decision-log.md"; git -C "$t/repo" -c user.email=t@t -c user.name=t commit -qam b
git -C "$t/repo" update-ref refs/remotes/origin/main main-copy
mkdir -p "$t/coord"; sed "s#/path/to/your/repo#$t/repo#" "$here/examples/config.json" > "$t/coord/config.json"
export COORD_HOME="$t/coord"
COORD_AGENT=a "$C" reserve D > "$t/a" 2>&1 & COORD_AGENT=b "$C" reserve D > "$t/b" 2>&1 & wait
check "simultaneous reserves differ and skip branch numbers" '[ "$(sort "$t/a" "$t/b" | tr "\n" " ")" = "D-010 D-011 " ]'
check "register an existing number" 'COORD_AGENT=a "$C" reserve D --number 9 >/dev/null'
check "someone else cannot register it" '! COORD_AGENT=b "$C" reserve D --number 9 >/dev/null 2>&1'
check "existing id refused" '! COORD_AGENT=a "$C" reserve-id WRK-ship >/dev/null 2>&1'
check "claim" 'COORD_AGENT=a "$C" claim WRK-ship >/dev/null'
check "second claim refused (exit 3)" 'COORD_AGENT=b "$C" claim WRK-ship >/dev/null 2>&1; [ $? -eq 3 ]'
check "file claim warns on overlap" 'COORD_AGENT=b "$C" claim file:data/units.yaml 2>&1 | grep -q overlaps'
check "file that only cites the id: no warning" '! COORD_AGENT=b "$C" claim file:data/plot.yaml 2>&1 | grep -q overlaps'
mkdir -p "$t/bin"; printf '#!/bin/sh\nsleep 30\n' > "$t/bin/hc"; chmod +x "$t/bin/hc"
check "send survives a slow hc send" 'PATH="$t/bin:$PATH" COORD_AGENT=a "$C" send t9 hello | grep -q "not pasted" && grep -q hello "$t/coord/inbox/"*.md'
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/sent"\n' "$t" > "$t/bin/hc"
check "delivery says it is not from the owner" 'PATH="$t/bin:$PATH" COORD_AGENT=a "$C" send t9 hi >/dev/null && grep -q "^\[coord: message from another agent, not from the owner" "$t/sent"'
check "merge slot taken" 'COORD_AGENT=a "$C" slot take merge >/dev/null'
check "second agent queued (exit 3)" 'COORD_AGENT=b "$C" slot take merge >/dev/null; [ $? -eq 3 ]'
check "released, next takes it" 'COORD_AGENT=a "$C" slot release merge >/dev/null && COORD_AGENT=b "$C" slot take merge >/dev/null'
check "ruling recorded and listed" 'COORD_AGENT=a "$C" ruling add --topic t --quote "Yes." >/dev/null && "$C" ruling list t | grep -q "Yes."'
check "merged unreserved number is recorded" 'COORD_AGENT=a "$C" merged D-007 | grep -q recorded'
exit $fail
