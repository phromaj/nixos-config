# Refresh the global agent skills (`~/.agents/skills`) managed by skills.sh
# (`npx skills`) and prune skills the upstream repos have decommissioned.
#
# Every call runs in global scope (-g) and installs only to the universal
# ~/.agents/skills (-a universal): without -a, skills.sh targets every agent it
# detects (~50 dot directories on a bare $HOME).
#
# Idempotent and safe to repeat: skills installed by other means are absent from
# the skills.sh lockfile, so they are never touched.

# Expose global skills to Claude Code (~/.claude/skills), one link per skill so
# Claude's ~/.claude/skills/synced/ stays untouched and bundled skills win.
link_claude_skills() {
  local src="$HOME/.agents/skills" dst="$HOME/.claude/skills" link skill name
  # Claude Code's bundled skill names: keep in sync when it adds more.
  local builtins=" artifact-capabilities artifact-design artifact-diagramming claude-api
    claude-in-chrome code-review dataviz fewer-permission-prompts init
    keybindings-help loop run schedule security-review simplify update-config "
  builtins=" $(tr -s '[:space:]' ' ' <<<"$builtins") "
  [[ -d "$src" ]] || { echo "claude skills: $src missing, nothing to link"; return 0; }
  mkdir -p "$dst"
  for link in "$dst"/*; do
    [[ -L "$link" && "$(readlink "$link")" == "$src/"* ]] || continue
    name=$(basename "$link")
    if [[ ! -e "$link" || "$builtins" == *" $name "* ]]; then
      rm "$link"
      echo "claude skills: unlinked $name"
    fi
  done
  for skill in "$src"/*; do
    [[ -f "$skill/SKILL.md" ]] || continue
    name=$(basename "$skill")
    [[ "$builtins" != *" $name "* && ! -e "$dst/$name" && ! -L "$dst/$name" ]] || continue
    ln -s "$src/$name" "$dst/$name"
    echo "claude skills: linked $name"
  done
}
# Whatever happens below, mirror ~/.agents/skills into ~/.claude/skills.
trap link_claude_skills EXIT

lock_file="${XDG_STATE_HOME:+$XDG_STATE_HOME/skills/.skill-lock.json}"
lock_file="${lock_file:-$HOME/.agents/.skill-lock.json}"

if [[ -f "$lock_file" ]]; then
  output="$(npx --yes skills update -y -g 2>&1)" || {
    printf '%s\n' "$output" >&2
    exit 1
  }

  # `npx skills update` skips deleting upstream-removed skills without a TTY:
  # harvest the exact names it reports as "deleted upstream" and remove them.
  deleted="$(
    printf '%s\n' "$output" \
      | sed -e 's/\x1b\[[0-9;]*[A-Za-z]//g' -e 's/\r//g' \
      | sed -n '/deleted upstream:/,/Skipping deletion/p' \
      | sed -n 's/^[[:space:]]*[•*] //p'
  )"

  if [[ -n "$deleted" ]]; then
    mapfile -t deleted_names <<<"$deleted"
    echo "skills: removing decommissioned upstream skills:"
    printf '  %s\n' "${deleted_names[@]}"
    npx --yes skills remove -y -g "${deleted_names[@]}"
  else
    echo "skills: all up to date"
  fi
fi

# From mattpocock/skills, keep only the productivity bucket (explicit allowlist
# so new engineering skills are not auto-installed). Remove any other lockfile-
# managed skill from that source in a single jq pass.
mattpocock_keep=(
  grilling grill-me handoff teach to-questionnaire wait-what writing-for-agents
)

if [[ -f "$lock_file" ]]; then
  mapfile -t to_remove < <(
    jq -r '
      .skills | to_entries[]
      | select(.value.source == "mattpocock/skills")
      | .key | select(. as $k | $ARGS.positional | index($k) | not)
    ' "$lock_file" --args "${mattpocock_keep[@]}"
  )
  if (( ${#to_remove[@]} > 0 )); then
    echo "skills: removing unwanted mattpocock/skills entries:"
    printf '  %s\n' "${to_remove[@]}"
    npx --yes skills remove -y -g "${to_remove[@]}"
  fi
fi

install_missing() {
  local source=$1; shift
  local name missing=()
  for name in "$@"; do
    [[ -n "$name" && ! -e "$HOME/.agents/skills/$name" ]] && missing+=("$name")
  done
  if (( ${#missing[@]} == 0 )); then
    echo "skills: $source — no new upstream skills"
    return
  fi
  echo "skills: installing new upstream skills from $source:"
  printf '  %s\n' "${missing[@]}"
  npx --yes skills add "$source" -y -g -a universal -s "${missing[@]}"
}

install_missing mattpocock/skills "${mattpocock_keep[@]}"

# Auto-discover all new skills published by janestreet/agent_skills.
mapfile -t janestreet_published < <(
  npx --yes skills add janestreet/agent_skills -l 2>&1 \
    | sed -e 's/\x1b\[[0-9;]*[A-Za-z]//g' -e 's/\r/\n/g' \
    | sed -n 's/^│    \([a-z0-9][a-z0-9._-]*\)$/\1/p' \
    | sort -u || true
)
install_missing janestreet/agent_skills "${janestreet_published[@]}"
