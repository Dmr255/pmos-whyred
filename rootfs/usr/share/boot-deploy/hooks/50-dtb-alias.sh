#!/bin/sh
# Nura's prebuilt kernel ships sdm636-xiaomi-whyred-<panel>.dtb, while
# deviceinfo_dtb asks for the base name sdm636-xiaomi-whyred.dtb. Create that
# alias so boot-deploy can find it.
#
# IMPORTANT: do NOT touch dr_mode here. The prebuilt DTB uses "peripheral",
# which is required for charging. Forcing "otg" makes dwc3 stay in host mode
# (no extcon/role-switch in mainline), so the PMIC limits VBUS input to 25 mA
# and the battery drains while "Charging".
set +e

if [ ! -e /boot/dtbs/qcom/sdm636-xiaomi-whyred.dtb ]; then
	for src in /boot/dtbs/qcom/sdm636-xiaomi-whyred-tianma.dtb \
	           /boot/dtbs/qcom/sdm636-xiaomi-whyred-shenchao.dtb; do
		[ -f "$src" ] && cp "$src" /boot/dtbs/qcom/sdm636-xiaomi-whyred.dtb && break
	done
fi
exit 0
