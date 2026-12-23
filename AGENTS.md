# Repository instructions

Machines: **homeserver** (headless NixOS NUC), **macbook** (nix-darwin + Homebrew Mac),
**vps** (headless NixOS VPS).

- Keep code, names, comments, docs and commits in English.
- Prefer native NixOS, nix-darwin and Home Manager options over scripts.
- Configure machines through this repo; keep credentials local, network changes reversible, and reboots manual.
- Verify with `nix run .#lint` and `bash scripts/ci/eval-hosts.sh`; fix the code, never weaken rules.
- Report checks run, and whether changes are pushed and activated.
