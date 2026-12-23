# nixos-config

**English** · [Français](README.fr.md)

Three machines in one flake: a home server, a Mac and a public VPS, checked,
deployed and updated from Git.

| Machine | What | Built from |
|---|---|---|
| **homeserver** | Intel NUC, NixOS | `modules/hosts/nixos/homeserver/` |
| **macbook** | Mac, nix-darwin + Homebrew | `modules/hosts/darwin/macbook/` |
| **vps** | ARM VPS, NixOS + web stack | `modules/hosts/nixos/vps/`, `modules/web-stack/` |

> Public edition of the private configuration I run. Private parts are left
> out; names, addresses, keys and secrets are placeholders. The history was
> rewritten as a guided tour: read the commits in order.

## Where things are

```text
modules/        every file is a flake-parts module, found by import-tree
  general/      how the repo works (Nix, nixpkgs, sops, checks)
  programs/     one module per program (fish, helix, git, claude...)
  services/     what runs in the background (ssh, deploy, CI, DNS...)
  web-stack/    the VPS's web services: one <app>.nix each
  hosts/        what each machine uses, and its encrypted secrets (sops)
scripts/        the scripts the modules wrap
lint/, tests/   architecture rules and tests
```

## Try it

```console
nix run .#lint                  # rules, formatting, dead code, shellcheck, gitleaks
bash scripts/ci/eval-hosts.sh   # evaluate the three machines, without building
python3 -m unittest discover -s tests
```

It does not deploy as is: replace the placeholders, the recipients in `.sops.yaml` and the `secrets.yaml` files first.
Working rules: [AGENTS.md](AGENTS.md). Details: the comment at the top of each file.
