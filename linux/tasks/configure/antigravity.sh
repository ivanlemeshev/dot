#!/usr/bin/env bash
#MISE description="Install Antigravity CLI"

set -euo pipefail

if [[ ! -x "$HOME/.local/bin/agy" ]]; then
  curl -fsSL https://antigravity.google/cli/install.sh | bash
fi
"$HOME/.local/bin/agy" --version
