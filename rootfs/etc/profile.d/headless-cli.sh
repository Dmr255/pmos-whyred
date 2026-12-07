# Headless console conveniences (no GUI, no Wayland/X11 variables).
export TERM=linux
export EDITOR=nano
export PAGER=less
alias ll='ls -la'
alias wifi='wpa_cli -i wlan0'
alias bt='dmesg -w'

# WCNSS / ath10k firmware is searched in both the standard location and the
# downstream Prima layout some blobs still expect.
export FWDIR=/lib/firmware
