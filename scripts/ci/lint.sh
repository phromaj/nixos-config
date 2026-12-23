#!/usr/bin/env bash
set -euo pipefail

architecture() {
  local template dir platform host rule rules=""
  local scan=(ast-grep scan --color never --report-style short)
  "${scan[@]}" "$@"

  # ast-grep cannot capture a directory name in an attribute regex.
  template=$(<lint/host-own-slots.yml.in)
  for dir in modules/hosts/*/*/; do
    [[ -d $dir ]] || continue
    # Only interpolate literal identifiers into YAML, globs and regexes.
    if [[ ! $dir =~ ^modules/hosts/([a-zA-Z0-9_-]+)/([a-zA-Z0-9_-]+)/$ ]]; then
      echo "Invalid host directory: $dir" >&2
      return 1
    fi
    platform=${BASH_REMATCH[1]}
    host=${BASH_REMATCH[2]}
    rule=${template//@platform@/$platform}
    rules+="${rule//@host@/$host}"$'\n---\n'
  done
  if [[ -n $rules ]]; then
    "${scan[@]}" --inline-rules "${rules%$'---\n'}" "$@"
  fi
}

statix_check() {
  local file status=0
  for file; do
    statix check --config . -- "$file" || status=1
  done
  return "$status"
}

scan_secrets() {
  gitleaks "$@" --no-banner --redact
}

files() {
  find . \( -name .git -o -name .direnv \) -prune \
    -o -type f -name "$1" -print0
}

case "${1:-all}" in
  all)
    ast-grep test --skip-snapshot-tests
    bash lint/test-host-own-slots.sh
    architecture
    files '*.nix' | xargs -0 -r nixfmt --check --
    statix_check .
    files '*.nix' | xargs -0 -r deadnix --fail --
    files '*.sh' | xargs -0 -r shellcheck
    scan_secrets dir .
    ;;
  architecture) shift; architecture "$@" ;;
  nixfmt) shift; nixfmt --check -- "$@" ;;
  statix) shift; statix_check "$@" ;;
  deadnix) shift; deadnix --fail -- "$@" ;;
  secrets-staged) scan_secrets git --pre-commit --staged ;;
  *)
    echo 'Usage: lint [all | {architecture,nixfmt,statix,deadnix} FILE... | secrets-staged]' >&2
    exit 2
    ;;
esac
