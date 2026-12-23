# Shared status line for Antigravity CLI (`agy`) and Claude Code (`claude`).
# Usage: statusline.sh <agy|claude>  (reads JSON payload on stdin).
agent=${1:-claude}
input=$(cat)

# Extract all scalar fields + cache % in a single jq invocation (NUL-separated).
mapfile -d "" -t f < <(jq -j '
  def s: if . == null then "" else tostring end;
  ((.context_window.current_usage // null) | if . == null then "" else
    ((.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)) as $t
    | if $t > 0 then ((.cache_read_input_tokens // 0) * 100 / $t | floor | tostring) else "" end
  end) as $cache
  | [
      (.model.display_name | s),
      ((.model.effort // .effort.level) | s),
      (.cycle_mode | s),
      (.context_window.used_percentage | s),
      ((.workspace.current_dir // .cwd) | s),
      (.vcs.branch | s),
      (.vcs.dirty | s),
      $cache,
      (.rate_limits.five_hour.used_percentage | s),
      (.rate_limits.five_hour.resets_at | s),
      (.rate_limits.seven_day.used_percentage | s),
      (.rate_limits.seven_day.resets_at | s),
      (.prompt_cache.expires_at | s),
      (.prompt_cache.warm | s)
    ] | .[] | ., "\u0000"
' <<<"$input" 2>/dev/null)

model=${f[0]:-} effort=${f[1]:-} mode=${f[2]:-} ctx=${f[3]:-} dir=${f[4]:-}
branch=${f[5]:-} dirty=${f[6]:-} cache=${f[7]:-}
h5=${f[8]:-} h5_reset=${f[9]:-} wk=${f[10]:-} wk_reset=${f[11]:-}
cache_exp=${f[12]:-} cache_warm=${f[13]:-}

if [[ -n $branch ]]; then
  [[ $dirty == true ]] && branch+="*"
elif [[ -n $dir || $agent == claude ]]; then
  git_dir=${dir:-.}
  branch=$(git -C "$git_dir" symbolic-ref --short -q HEAD 2>/dev/null || git -C "$git_dir" rev-parse --short HEAD 2>/dev/null)
  [[ -n $branch && -n $(git -C "$git_dir" status --porcelain 2>/dev/null | head -1) ]] && branch+="*"
fi

color() { # green < 50, yellow < 80, red otherwise
  local p=${1%.*}
  if   (( p >= 80 )); then printf '\e[31m'
  elif (( p >= 50 )); then printf '\e[33m'
  else printf '\e[32m'; fi
}
fmt() { [[ -n $1 ]] && printf '%s%d%%\e[0m' "$(color "$1")" "${1%.*}" || printf '–'; }
reset_in() {
  local s=${1%.*}
  [[ -z $s ]] || (( s <= 0 )) && return
  if (( s >= 86400 )); then printf ' (%dd%dh)' $((s/86400)) $((s%86400/3600))
  elif (( s >= 3600 )); then printf ' (%dh%02d)' $((s/3600)) $((s%3600/60))
  else printf ' (%dm)' $(( (s+59)/60 )); fi
}

out=""
[[ -n $dir || $agent == claude ]] && out+="\e[34m${dir##*/}\e[0m"
[[ -n $branch ]] && out+="${out:+ }\e[35m${branch}\e[0m"

if [[ $agent == agy ]]; then
  out+="${out:+ │ }\e[36m${model:-Antigravity}\e[0m"
  [[ -n $effort && "${model,,}" != *"${effort,,}"* ]] && out+=" ${effort}"
  [[ -n $mode ]] && out+=" \e[33m[${mode}]\e[0m"
  out+=" │ ctx $(fmt "$ctx") cache ${cache:-–}${cache:+%}"
  while IFS=$'\t' read -r bucket used reset_s; do
    [[ -n $bucket ]] && out+=" │ ${bucket} $(fmt "$used")$(reset_in "$reset_s")"
  done < <(jq -r '
    (.quota // {}) | to_entries[]
    | select((.key | startswith("3p-") | not) and .value.disabled != true and .value.remaining_fraction != null)
    | [
        (.key | sub("^gemini-"; "") | sub("weekly$"; "week")),
        (((1 - .value.remaining_fraction) * 100 | round) | if . < 0 then 0 elif . > 100 then 100 else . end),
        (.value.reset_in_seconds // 0)
      ] | @tsv
  ' <<<"$input" 2>/dev/null)
else
  now=$(date +%s)
  cache_note=""
  if [[ -n $cache_exp || $cache_warm == false ]]; then
    left=$(( ${cache_exp:-0} - now ))
    if [[ $cache_warm == false ]] || (( left <= 0 )); then cache_note=" \e[31mcold\e[0m"
    else cache_note=" ⏳$(( (left+59)/60 ))m"; fi
  fi
  out+=" │ \e[36m${model:-Claude}\e[0m ${effort:-–}"
  out+=" │ ctx $(fmt "$ctx") cache ${cache:-–}${cache:+%}${cache_note}"
  out+=" │ 5h $(fmt "$h5")$([[ -n $h5_reset ]] && reset_in $(( ${h5_reset%.*} - now )))"
  out+=" │ week $(fmt "$wk")$([[ -n $wk_reset ]] && reset_in $(( ${wk_reset%.*} - now )))"
fi

printf '%b' "$out"
