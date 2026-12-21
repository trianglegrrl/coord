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
# --- survey round: notices, handover, rulings, slots, home map ---
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/sent-all"\n' "$t" > "$t/bin/hc"; export PATH="$t/bin:$PATH"
inbox_has() { grep -q "$2" "$t/coord/inbox/$1.md" 2>/dev/null; }
COORD_AGENT=a "$C" watch D-012 >/dev/null
COORD_AGENT=a "$C" board >/dev/null
git -C "$t/repo" checkout -q main-copy && printf '## D-012 merged\n' >> "$t/repo/docs/decision-log.md" \
  && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -qam "D-012 lands" && git -C "$t/repo" update-ref refs/remotes/origin/main main-copy \
  && git -C "$t/repo" checkout -q feature
check "merged tells holders main moved" 'COORD_AGENT=b "$C" merged D-012 | grep -q "told a" && inbox_has a "main moved to"'
check "watched number reported on main" 'inbox_has a "D-012 is on main"'
check "board shows main" 'COORD_AGENT=a "$C" board | grep -q "^Main .*D-012 lands"'
check "claim near expiry gets a reminder" 'COORD_AGENT=a "$C" claim topic:soon --hours 1 >/dev/null && COORD_AGENT=a "$C" board >/dev/null && inbox_has a "topic:soon expires"'
check "unclaim --branch releases that branch" 'COORD_AGENT=a "$C" claim topic:x --branch br1 >/dev/null && COORD_AGENT=a "$C" claim topic:y --branch br1 >/dev/null && COORD_AGENT=a "$C" unclaim --branch br1 | grep -q "released 2"'
check "handover moves claims and shows retired" 'COORD_AGENT=c "$C" handover a c >/dev/null && "$C" board 2>/dev/null | grep -q "WRK-ship .* c " && "$C" board | grep -q "a .*retired, topics passed to c"'
check "send to a retired agent warns" 'COORD_AGENT=b "$C" send a hi 2>&1 | grep -q "is retired"'
check "paraphrase needs a source" '! COORD_AGENT=b "$C" ruling add --topic mind --quote "Minds fly." --paraphrase yes >/dev/null 2>&1'
check "paraphrase marked, with decision status" 'COORD_AGENT=b "$C" ruling add --topic mind --quote "Minds fly." --paraphrase yes --decision D-012 >/dev/null && "$C" ruling find minds fly | grep -q "paraphrase, not their words" && "$C" ruling find minds | grep -q "D-012 on main"'
check "decision not on main yet is said" 'COORD_AGENT=b "$C" ruling add --topic ship --quote "Two hulls." --decision D-099 --answer-to "how many hulls?" >/dev/null && "$C" ruling find hulls | grep -q "D-099 not on main yet" && "$C" ruling find hulls | grep -q "Question: \"how many hulls?\""'
check "add lists earlier rulings on the topic" 'COORD_AGENT=b "$C" ruling add --topic mind --quote "Minds swim." 2>&1 | grep -q "earlier rulings on mind: R-"'
check "ruling link adds a line" 'r=$("$C" ruling find swim | head -1 | cut -d" " -f2) && COORD_AGENT=b "$C" ruling link $r --supersedes R-2 >/dev/null && "$C" ruling show $r | grep -q "Supersedes: R-2"'
check "ruling list --by filters" '"$C" ruling list --by b | grep -q "Two hulls" && ! "$C" ruling list --by a | grep -q "Two hulls"'
check "touches: claim warns" 'COORD_AGENT=b "$C" ruling add --topic t2 --quote "Keep it." --touches CON-x >/dev/null && COORD_AGENT=d "$C" claim CON-x 2>&1 | grep -q "rulings that touch CON-x"'
check "light slot runs beside heavy" 'COORD_AGENT=a "$C" slot take heavy >/dev/null && COORD_AGENT=b "$C" slot take light >/dev/null'
check "queue says how long the holder has had it" 'COORD_AGENT=c "$C" slot take heavy 2>&1 | grep -q "for 0 min so far"'
check "board lists a local-only branch named in a claim" 'COORD_AGENT=b "$C" claim topic:z --branch feature >/dev/null && "$C" board | grep -q "feature .* local only"'
# --- review fixes ---
land() { git -C "$t/repo" checkout -q main-copy && printf "$2" >> "$t/repo/$1" && git -C "$t/repo" add -A && git -C "$t/repo" -c user.email=t@t -c user.name=t commit -qm "$3" && git -C "$t/repo" update-ref refs/remotes/origin/main main-copy && git -C "$t/repo" checkout -q feature; }
land data/units.yaml '  - id: WRK-landing-capsule\n' "capsule"
check "watch: a longer id is not the watched one" 'COORD_AGENT=e "$C" watch WRK-landing | grep -q "^watching"'
COORD_AGENT=e "$C" claim file:data/notes.txt >/dev/null; "$C" board >/dev/null
land data/notes.txt 'first\n' "first change"; land docs/other.md 'second\n' "second change"
check "main moved lists files of every merge since the last look" 'COORD_AGENT=b "$C" board >/dev/null && grep "main moved" "$t/coord/inbox/e.md" | tail -1 | grep -q "data/notes.txt" && grep "main moved" "$t/coord/inbox/e.md" | tail -1 | grep -q "file:data/notes.txt"'
COORD_AGENT=f "$C" watch D-013 >/dev/null; land docs/decision-log.md '## D-013 x\n' "D-013"
check "the merger sees its own watch notice" 'COORD_AGENT=f "$C" merged D-013 2>&1 | grep -q "D-013 is on main"'
COORD_AGENT=b "$C" slot release heavy >/dev/null 2>&1; COORD_AGENT=a "$C" slot release heavy >/dev/null 2>&1; COORD_AGENT=c "$C" slot release heavy >/dev/null 2>&1
COORD_AGENT=b "$C" slot release merge >/dev/null 2>&1; COORD_AGENT=g "$C" slot take merge >/dev/null 2>&1; COORD_AGENT=h "$C" slot take merge >/dev/null 2>&1
check "retire frees the slot and tells the next in line" 'COORD_AGENT=g "$C" retire >/dev/null && inbox_has h "merge slot is free (g retired)"'
check "pasted copy is one line, inbox keeps the text" ': > "$t/sent-all"; COORD_AGENT=a "$C" send h "$(printf "one\ntwo\033[201~three")" >/dev/null && [ "$(wc -l < "$t/sent-all")" -eq 1 ] && ! grep -q "$(printf "\033")" "$t/sent-all" && grep -q "^two" "$t/coord/inbox/h.md"'
mkdir -p "$t/elsewhere" "$t/cfg"
check "home map: a folder outside finds coord" 'XDG_CONFIG_HOME="$t/cfg" "$C" home add "$t/elsewhere" >/dev/null && (cd "$t/elsewhere" && env -u COORD_HOME XDG_CONFIG_HOME="$t/cfg" COORD_AGENT=a "$C" inbox >/dev/null)'
exit $fail
