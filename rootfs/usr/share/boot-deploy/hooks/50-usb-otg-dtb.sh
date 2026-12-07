#!/bin/sh
# Enable USB OTG host mode without rebuilding the kernel: patch the *compiled*
# DTB(s) that boot-deploy is about to append, flipping dwc3 from peripheral to
# otg. Requires the `dtc` package in the rootfs.
set +e
command -v dtc >/dev/null 2>&1 || exit 0

for dtb in /boot/dtbs/qcom/sdm636-xiaomi-whyred*.dtb; do
	[ -f "$dtb" ] || continue
	src=$(mktemp)
	out=$(mktemp)
	dtc -I dtb -O dts -o "$src" "$dtb" 2>/dev/null || { rm -f "$src" "$out"; continue; }
	grep -q 'dr_mode = "peripheral"' "$src" || { rm -f "$src" "$out"; continue; }
	sed -i 's/dr_mode = "peripheral"/dr_mode = "otg"/' "$src"
	if dtc -I dts -O dtb -o "$out" "$src" 2>/dev/null && [ -s "$out" ]; then
		cp "$out" "$dtb"
	fi
	rm -f "$src" "$out"
done
exit 0
