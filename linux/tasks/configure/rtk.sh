#!/usr/bin/env bash
#MISE description="Install RTK"

set -euo pipefail

# NOTE: The rtk crate on crates.io is a different project.
if [[ ! -x "$HOME/.local/bin/rtk" ]]; then
  cargo install --git https://github.com/rtk-ai/rtk --tag v1.3.0 rtk --locked --root "$HOME/.local"
fi
"$HOME/.local/bin/rtk" --version
