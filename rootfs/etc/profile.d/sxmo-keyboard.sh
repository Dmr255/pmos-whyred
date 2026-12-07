# SXMO keyboard: use wvkbd and let SXMO manage open/close via its hooks.
export XKB_DEFAULT_LAYOUT=us
export XKB_DEFAULT_MODEL=pc105
export SXMO_KEYBOARD=wvkbd-mobintl
export MESA_LOADER_DRIVER_OVERRIDE=msm
export GALLIUM_DRIVER=freedreno
unset LIBGL_ALWAYS_SOFTWARE
export XDG_DATA_DIRS="/etc/xdg:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
