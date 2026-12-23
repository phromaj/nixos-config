# nixos-config

[English](README.md) · **Français**

Trois machines dans un seul flake : un serveur à la maison, un Mac et un VPS
public, vérifiés, déployés et mis à jour depuis Git.

| Machine | Quoi | Construite depuis |
|---|---|---|
| **homeserver** | NUC Intel, NixOS | `modules/hosts/nixos/homeserver/` |
| **macbook** | Mac, nix-darwin + Homebrew | `modules/hosts/darwin/macbook/` |
| **vps** | VPS ARM, NixOS + services web | `modules/hosts/nixos/vps/`, `modules/web-stack/` |

> Édition publique de la configuration privée que j'utilise. Les parties
> privées n'y sont pas ; noms, adresses, clés et secrets sont fictifs.
> L'historique a été réécrit comme une visite guidée : lire les commits dans l'ordre.

## Où sont les choses

```text
modules/        chaque fichier est un module flake-parts, trouvé par import-tree
  general/      le fonctionnement du dépôt (Nix, nixpkgs, sops, checks)
  programs/     un module par programme (fish, helix, git, claude...)
  services/     ce qui tourne en fond (ssh, déploiement, CI, DNS...)
  web-stack/    les services web du VPS : un <appli>.nix chacun
  hosts/        ce que chaque machine utilise, et ses secrets chiffrés (sops)
scripts/        les scripts que les modules enveloppent
lint/, tests/   règles d'architecture et tests
```

## Essayer

```console
nix run .#lint                  # règles, formatage, code mort, shellcheck, gitleaks
bash scripts/ci/eval-hosts.sh   # évalue les trois machines, sans rien construire
python3 -m unittest discover -s tests
```

Elle ne se déploie pas telle quelle : remplacer d'abord les valeurs fictives, les destinataires de `.sops.yaml` et les fichiers `secrets.yaml`.
Règles de travail : [AGENTS.md](AGENTS.md). Détails : le commentaire en tête de chaque fichier.
