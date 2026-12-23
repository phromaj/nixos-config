#!/usr/bin/env bash
# Evaluate every machine of the flake (seconds, no build): the pre-push check
# of AGENTS.md, run by the hook in modules/general/git-hooks.nix or by hand.
set -euo pipefail
cd "$(dirname "$0")/../.."
list() {
  nix eval --raw ".#$1" --apply "cs: builtins.concatStringsSep \"\" (map (n: n + \" \" + cs.\${n}.$2 + \"\\n\") (builtins.attrNames cs))"
}
# Both evaluations write to the same SQLite cache.
list nixosConfigurations config.system.build.toplevel.drvPath
list darwinConfigurations system.drvPath
