#!/bin/bash
# One-line install for Google Calendar Clock:
#
#   curl -fsSL https://raw.githubusercontent.com/rlimapro/omarchy-gcal-clock/main/install.sh | bash
#
# Adds the plugin with `omarchy plugin add`, then runs its guided setup
# (dependencies, Google sign-in, first sync, bar placement).

set -euo pipefail

REPO="https://github.com/rlimapro/omarchy-gcal-clock.git"
ID="io.github.rlimapro.gcal-clock"
DIR="$HOME/.config/omarchy/plugins/$ID"

command -v omarchy >/dev/null || { echo "Google Calendar Clock needs Omarchy." >&2; exit 1; }

if [[ ! -d $DIR ]]; then
  # Without --enable: the setup decides where it goes on the bar.
  omarchy plugin add "$REPO" --yes
fi

exec bash "$DIR/setup" </dev/tty
