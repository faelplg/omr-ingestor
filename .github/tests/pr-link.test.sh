#!/usr/bin/env bash
# Run by hand: bash .github/tests/pr-link.test.sh
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
workflow="$script_dir/../workflows/pr-link.yml"
# Extract the named step's real run block; never maintain a second matcher here.
logic=$(awk '
  /^      - name: Check issue link$/ { step = 1; next }
  step && /^        run: \|$/ { block = 1; next }
  block && /^          / { sub(/^          /, ""); print; next }
  block && /^$/ { print; next }
  block { exit }
' "$workflow")
[[ -n "$logic" ]] || { printf '%s\n' 'FAIL: workflow shell block not found'; exit 1; }

count=0
check() {
  local name=$1 title=$2 body=$3 author_type=$4 author_login=$5 expected=$6 fragment=$7
  local output status=0
  output=$(TITLE="$title" BODY="$body" AUTHOR_TYPE="$author_type" AUTHOR_LOGIN="$author_login" \
    bash -c "$logic" 2>&1) || status=$?
  if [[ "$status" != "$expected" || "$output" != *"$fragment"* ]]; then
    printf 'FAIL: %s (expected exit %s, got %s)\n%s\n' "$name" "$expected" "$status" "$output"
    exit 1
  fi
  count=$((count + 1))
  printf 'PASS: %s\n' "$name"
}

pass='Issue link check passed.'
# Backticks are literal Markdown in the expected error message.
# shellcheck disable=SC2016
missing='::error::Add `Refs #N`'
conflict='::error::This PR uses Refs but also has a closing phrase'
skip='::notice::Skipping issue link check for a bot author.'

template=$(cat "$script_dir/../pull_request_template.md")
check 'unedited real template has no issue link' '' "$template" User faelplg 1 "$missing"
edited_template=${template/Refs #$'\n'/Refs #12$'\n'}
check 'real template with issue filled in' '' "$edited_template" User faelplg 0 "$pass"

check 'no link' 'Update checks' '' User faelplg 1 "$missing"
check 'body Refs link' 'Update checks' 'Refs #12' User faelplg 0 "$pass"
check 'Closes link' '' 'Closes #12' User faelplg 0 "$pass"
check 'stray closing phrase' '' 'Refs #12; this will close #82' User faelplg 1 "$conflict"
check 'cross-repository link' '' 'Closes faelplg/radiant#5' User faelplg 0 "$pass"
check 'bot type' '' '' Bot automation 0 "$skip"
check 'bot login suffix' '' '' User 'dependabot[bot]' 0 "$skip"
check 'case-insensitive bot suffix' '' '' User 'automation[BOT]' 0 "$skip"
check 'suffix is required for bot login' '' '' User 'bot-helper' 1 "$missing"
check 'prefix is not a link' '' 'prefix #1' User faelplg 1 "$missing"
check 'suffix is not a link' '' 'suffix #3' User faelplg 1 "$missing"
check 'bugfixes is not a link' '' 'bugfixes #2' User faelplg 1 "$missing"
check 'embedded words are not closing phrases' '' 'Refs #12; prefix #1; suffix #3; bugfixes #2' User faelplg 0 "$pass"
check 'plain issue mention' '' 'Refs #12; see #82' User faelplg 0 "$pass"
check 'title-only link' 'Refs #12' '' User faelplg 0 "$pass"
check 'mixed links in title and body' 'Closes #1' 'Refs #2' User faelplg 1 "$conflict"
check 'closing one issue and mentioning another' 'Closes #1' 'Related: #2' User faelplg 0 "$pass"
check 'referencing one issue and mentioning another' 'Refs #1' 'Related: #2' User faelplg 0 "$pass"
check 'case-insensitive keyword' '' 'rEfS #12' User faelplg 0 "$pass"
check 'optional colon' '' 'Fixes: #7' User faelplg 0 "$pass"
check 'list first reference qualifies' '' 'Refs #1, #2' User faelplg 0 "$pass"
check 'code block link counts' '' $'```text\nRefs #12\n```' User faelplg 0 "$pass"
check 'code block closing phrase counts' 'Refs #12' $'```text\nclose #82\n```' User faelplg 1 "$conflict"
check 'bare URL is not a link' '' 'https://github.com/faelplg/radiant/issues/12' User faelplg 1 "$missing"
check 'literal phrase inside URL counts' '' 'https://example.test/?text=Refs #12' User faelplg 0 "$pass"
check 'keyword and reference must share a line' '' $'Refs\n#12' User faelplg 1 "$missing"
check 'invalid numeric suffix' '' 'Refs #12abc' User faelplg 1 "$missing"
# Command substitutions are literal fixture data and must not execute.
# shellcheck disable=SC2016
check 'shell input remains data' 'Refs #12' '$(exit 99); `exit 99`; "quoted"' User faelplg 0 "$pass"

for phrase in \
  'fixes https://github.com/faelplg/radiant/issues/82' \
  'close http://github.com/faelplg/radiant/issues/82' \
  'close:#82' \
  '**close** #82' \
  '**Closes** #1' \
  'Closes [#82](url)'; do
  check "Refs conflicts with $phrase" 'Refs #12' "$phrase" User faelplg 1 "$conflict"
done
for phrase in 'close:#82' '**close** #82' '**Closes** #1' 'Closes [#82](url)' \
  '__Closes__ #1' 'Refs:#12' '**Refs** [#12](url)'; do
  check "accepted formatting: $phrase" '' "$phrase" User faelplg 0 "$pass"
done
for phrase in \
  'fixes https://github.com/faelplg/radiant/issues/82' \
  'close http://github.com/faelplg/radiant/issues/82' \
  'fixes#2' 'close#82'; do
  check "not a qualifying link: $phrase" '' "$phrase" User faelplg 1 "$missing"
done
check 'no separator is not a closing phrase' 'Refs #12' 'fixes#2; close#82' User faelplg 0 "$pass"
check 'formatted Refs still conflicts' '**Refs** [#12](url)' 'close:#82' User faelplg 1 "$conflict"
check 'lookalike host is not a GitHub closing URL' 'Refs #12' 'fixes https://githubXcom/o/r/issues/82' User faelplg 0 "$pass"

for keyword in Close Closed Fix Fixed Ref; do
  check "accepted variant $keyword" '' "$keyword #12" User faelplg 0 "$pass"
done
for keyword in Resolve Resolves Resolved References Reference; do
  check "not an accepted link: $keyword" '' "$keyword #12" User faelplg 1 "$missing"
done
for keyword in close closes closed fix fixes fixed resolve resolves resolved; do
  check "closing phrase: $keyword" 'Refs #12' "$keyword: faelplg/radiant#82" User faelplg 1 "$conflict"
done
printf 'All %s pr-link tests passed.\n' "$count"
