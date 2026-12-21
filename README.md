# coord

Coordination for several agents (or people) working in one git repo at once, each in their own branch or worktree.

It fixes three ways parallel work goes wrong:

- **Two agents take the same next number** (a decision number, an open-question number, a new id). `coord reserve` hands out numbers under a lock, after reading every branch, every worktree's uncommitted files, optionally the full git history, and every live reservation.
- **Main moves between your checks and your merge.** `coord slot take merge` is a one-at-a-time merge queue; `coord slot take heavy` keeps full test runs from overloading the machine at the same moment.
- **Second-hand decisions.** `coord ruling add` records the owner's words, said to the agent that records them; others check `coord ruling list` before acting on a ruling passed on to them.

Plus claims on ids, topics or files (with warnings when an id claim and a file claim cover the same thing), and messages that are kept in an inbox as well as pasted into a [Herdr](https://herdr.dev) terminal with `hc send`.

State lives in a folder outside git (`state/state.json`, `rulings.md`, `inbox/`), so every worktree sees it live. Every change is made under an exclusive `flock`. Holdings expire (reservations 72 h, claims 48 h, merge slot 3 h, heavy slot 2 h) and `coord renew` extends them.

## Set up a project

1. Make a coord folder outside the repo, e.g. `<repo>-work/coord/`, and copy `examples/config.json` into it.
2. Set `repo` to the main checkout, and describe each number series: `pattern` (a Python regex with one group for the number), `grep` (the same as an extended regex for `git grep`), `paths` to search, optional `dir` + `file_pattern` for one-file-per-number layouts, `history: true` if numbers can disappear from the files but must never be reused, and `format`.
3. Set `owner` to the name of the person who rules (shown in every delivered message: "from another agent, not from <owner>"). Optionally set `defines`, the regex for a line that defines an id (`{id}` stands for it; default `id: X`), used by claim overlap warnings.
4. Optionally add a `README.md` there with the project's own rules.

coord finds the folder from the current directory upward (`<dir>/coord/config.json`, or the sibling `<dir>-work/coord/config.json`), or from `$COORD_HOME`. Identity is `$COORD_AGENT`, else the Herdr terminal (`$HC_TERMINAL_ID`) and its tab name.

## Commands

```
coord board                               main, machine load, agents and their branches, slots, holdings, unread
coord reserve D [--for T] [--branch B]    next free number in series D
coord reserve D --number 110              register a number you already use
coord reserve-id WRK-name                 reserve a new named id
coord merged D-112 | coord release D-112  merged: everyone holding something hears main moved
coord watch D-115 [--off]                 a message when it is on main
coord claim <id | topic:x | file:path> [--for T] [--branch B] [--hours N]
coord unclaim <thing> ... | --branch B | --all;  coord renew
coord slot take|wait|release merge|heavy|light [--for T] [--after D-112]
coord ruling add --topic T --quote "..." [--answer-to Q] [--decision D-n] [--pr N] [--touches IDS] [--supersedes R-n]
coord ruling add --paraphrase yes ... --decision D-n|--pr N|--source T   marked: not the owner's words
coord ruling list [words] [--mine|--by T] | find WORDS | show R-n | link R-n ... | strike R-n --reason T
coord send <terminal> "text" | coord inbox [--all]
coord handover <from> <to> [--file F] | coord retire [--to T] [--file F]
coord home add <folder>                   a folder outside the project finds this coord folder
```

Exit code 3 means "someone else holds it" or "you are queued".

Requires Python 3.9+ and git; `hc` (herdr-core) for pasting messages and the board's branch column, `herdr-app` for its agent list (config key `space`: the Herdr space's name).

## Tests

`tests/test.sh` runs every command against a throwaway repo.

## Used by

`skills/coordinating-agents/` is the agent skill that tells agents when to use each command; its `scripts/coord` links to the script here. dot (trianglegrrl/dotfiles) clones this repo on every machine, links the skill into `~/.claude/skills` and puts `coord` on PATH.
