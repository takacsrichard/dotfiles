#!/usr/bin/env bash
#
# daily todoist sweep:
#   1. back up every active task to ~/sys/ksh/todoist/tasks_YYYYMMDD.json
#   2. if a project called "unactionable" exists, ask claude haiku to look
#      at everything NOT already in it and flag tasks that aren't real
#      actions (open questions, notes, journal entries, etc), then move
#      those into "unactionable"
#
# claude is only asked to classify and return task ids - it never touches
# todoist directly. this script does the actual moving, so a bad/garbled
# model response can't silently do anything beyond failing to parse.

set -euo pipefail

backup_dir="/home/richard/sys/ksh/todoist"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

date_str="$(date +%Y%m%d)"
mkdir -p "$backup_dir"

export TODOIST_API_TOKEN="$(cat /run/agenix/todoist-token)"

echo "==> backing up tasks..."
td task list --all --json --full > "$backup_dir/tasks_${date_str}.json"
echo "==> backup written to $backup_dir/tasks_${date_str}.json"

echo "==> checking for 'unactionable' project..."
if ! td project view unactionable >/dev/null 2>&1; then
  echo "==> no 'unactionable' project found, nothing to sweep."
  exit 0
fi

echo "==> pulling actionable-looking tasks (everything outside #unactionable)..."
td task list --all --filter '!#unactionable' --json > "$tmp_dir/candidates.json"

candidate_count="$(jq '.results | length' "$tmp_dir/candidates.json")"
if [ "$candidate_count" -eq 0 ]; then
  echo "==> nothing outside #unactionable, nothing to sweep."
  exit 0
fi

# trim to just what the model needs: id, content, description
jq '[.results[] | {id, content, description}]' "$tmp_dir/candidates.json" > "$tmp_dir/slim.json"

prompt="$(cat <<'EOF'
You will be given a JSON array of Todoist tasks, each with "id", "content",
and "description". Classify each one as ACTIONABLE (a real, concrete next
step someone can go do) or UNACTIONABLE (an open question, an undecided
either/or, a reflection/note-to-self, or anything else that isn't a step).

Respond with ONLY a JSON array of the "id" strings for tasks you classify
as UNACTIONABLE. No prose, no markdown fences. If none qualify, respond
with exactly [].

Tasks:
EOF
)"
full_prompt="${prompt}
$(cat "$tmp_dir/slim.json")"

echo "==> asking claude haiku to classify ${candidate_count} tasks..."
raw_response="$(claude -p "$full_prompt" \
  --model claude-haiku-4-5-20251001 \
  --output-format text \
  --disallowedTools "Bash Edit Write Agent WebSearch WebFetch NotebookEdit Artifact" \
  < /dev/null)"

# the model may still wrap the array in fences despite instructions - pull
# out the first [...] blob rather than trusting raw_response verbatim
ids_json="$(echo "$raw_response" | grep -o '\[.*\]' | head -1)"
if [ -z "$ids_json" ]; then
  echo "==> couldn't find a JSON array in claude's response, aborting sweep." >&2
  echo "--- raw response ---" >&2
  echo "$raw_response" >&2
  exit 1
fi

id_count="$(echo "$ids_json" | jq 'length')"
echo "==> claude flagged ${id_count} task(s) as unactionable."

if [ "$id_count" -eq 0 ]; then
  echo "==> nothing to move."
  exit 0
fi

echo "$ids_json" | jq -r '.[]' | while read -r id; do
  echo "    moving id:$id -> unactionable"
  td task move "id:$id" --project unactionable
done

echo "==> sweep done."
