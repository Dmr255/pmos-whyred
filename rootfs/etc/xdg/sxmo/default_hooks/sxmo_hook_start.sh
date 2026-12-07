#!/bin/sh
setsid -f sxmo_keyboard.sh open >/dev/null 2>&1
exec /usr/share/sxmo/default_hooks/sxmo_hook_start.sh "$@"
