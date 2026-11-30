#!/usr/bin/env bash
set -euxo pipefail

cd "$GITHUB_WORKSPACE"

sudo apt-get update -qq
sudo apt-get install -y -qq debootstrap qemu-user-static binfmt-support e2fsprogs zip unzip python3
docker run --rm --privileged multiarch/qemu-user-static --reset -p yes

gh release download pmos-whyred-202611290906 --repo Dmr255/pmos-whyred --pattern '*.zip' --dir /tmp
mkdir -p /tmp/pmos /tmp/pmosroot
unzip -q /tmp/pmos-whyred.zip -d /tmp/pmos -x 'rootfs.tar.gz'
unzip -p /tmp/pmos-whyred.zip rootfs.tar.gz | sudo tar -xz -C /tmp/pmosroot

sudo debootstrap --foreign --arch=arm64 bookworm /tmp/debian http://deb.debian.org/debian
sudo cp /usr/bin/qemu-aarch64-static /tmp/debian/usr/bin/
printf '#!/bin/sh\nexit 101\n' | sudo tee /tmp/debian/usr/sbin/policy-rc.d >/dev/null
sudo chmod 755 /tmp/debian/usr/sbin/policy-rc.d
sudo chroot /tmp/debian /debootstrap/debootstrap --second-stage

sudo tee /tmp/debian/etc/apt/sources.list >/dev/null <<'EOF'
deb http://deb.debian.org/debian bookworm main
deb http://deb.debian.org/debian bookworm-updates main
deb http://security.debian.org/debian-security bookworm-security main
EOF

sudo chroot /tmp/debian env DEBIAN_FRONTEND=noninteractive apt-get update
sudo chroot /tmp/debian env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  xfce4 dbus-x11 fontconfig fonts-dejavu-core fonts-liberation xfonts-base xfonts-75dpi \
  sudo openssh-server busybox-static kmod udev locales nano

sudo chroot /tmp/debian bash -c 'useradd -u 10000 -m -s /bin/bash user; echo "user:147147" | chpasswd; usermod -aG sudo,audio,video,input user; echo "user ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/user; chmod 440 /etc/sudoers.d/user'
sudo chroot /tmp/debian bash -c 'echo debian-whyred > /etc/hostname; echo "en_US.UTF-8 UTF-8" > /etc/locale.gen; locale-gen; update-locale LANG=en_US.UTF-8'

sudo mkdir -p /tmp/debian/lib/modules /tmp/debian/lib/firmware /tmp/debian/etc/firmware
sudo cp -a /tmp/pmosroot/lib/modules/. /tmp/debian/lib/modules/ 2>/dev/null || true
sudo cp -a /tmp/pmosroot/usr/lib/firmware/. /tmp/debian/lib/firmware/ 2>/dev/null || true
sudo cp -a /tmp/pmosroot/lib/firmware/. /tmp/debian/lib/firmware/ 2>/dev/null || true
sudo cp -a /tmp/pmosroot/firmware/. /tmp/debian/etc/firmware/ 2>/dev/null || true

cat > /tmp/mkboot.py <<'PY'
import struct, gzip, os

img = open('/tmp/pmosroot/boot/boot.img', 'rb').read()
ks, ka, rs, ra, ss, sa, ta, ps = struct.unpack('<8I', img[8:40])
ro = ps + ((ks + ps - 1) // ps) * ps
kernel = img[ps:ps + ks]
dtb = img[ro + rs:]

def pad4(b):
    return b + b'\0' * ((-len(b)) % 4)

def entry(name, body, mode, is_link=False):
    fields = [
        '070701',
        '00000001',
        format(mode, '08x'),
        '00000000',
        '00000000',
        '00000001',
        '00000000',
        format(len(body), '08x'),
        '00000000',
        '00000000',
        '00000000',
        '00000000',
        format(len(name) + 1, '08x'),
        '00000000',
    ]
    return ''.join(fields).encode('ascii') + name.encode() + b'\0' + pad4(body)

init = b'''#!/bin/sh
/bin/mount -t proc proc /proc
/bin/mount -t sysfs sysfs /sys
/bin/mount -t devtmpfs devtmpfs /dev
/bin/mkdir -p /newroot
OK=0
for r in /dev/block/bootdevice/by-name/userdata /dev/block/by-name/userdata /dev/block/mmcblk0p61; do
  if [ -e "$r" ]; then /bin/mount -t ext4 -o rw "$r" /newroot && OK=1 && break; fi
done
/bin/mkdir -p /newroot/tmp
exec >/newroot/tmp/boot-debug.log 2>&1
set -x
echo "root_mount=$OK"
/bin/dmesg > /newroot/tmp/dmesg.log 2>/dev/null || true
/bin/exec /bin/switch_root /newroot /sbin/init
'''

busybox = open('/tmp/debian/bin/busybox', 'rb').read()
out = bytearray()
out += entry('init', init, 0o100755)
for d in [b'', b'bin', b'dev', b'proc', b'sys', b'newroot', b'lib']:
    out += entry(d.decode() + '/' if d else '', b'', 0o100755)
out += entry('bin/busybox', busybox, 0o100755)
for link in ['sh', 'mount', 'mkdir', 'switch_root', 'dmesg']:
    out += entry('bin/' + link, b'busybox', 0o120777, True)
out += b'\0' * 136
new_rd = gzip.compress(bytes(out), mtime=0)

hdr = bytearray(img[:ps])
struct.pack_into('<I', hdr, 16, len(new_rd))
newimg = bytes(hdr) + kernel + b'\0' * (ro - (ps + ks)) + new_rd
newimg += b'\0' * ((-len(newimg)) % ps) + dtb
os.makedirs('/tmp/debian/boot', exist_ok=True)
open('/tmp/debian/boot/boot.img', 'wb').write(newimg)
print('boot.img', len(newimg))
PY

sudo python3 /tmp/mkboot.py

sudo tar -czf /tmp/pmos/rootfs.tar.gz -C /tmp/debian .
sudo mkdir -p /tmp/debzip/META-INF/com/google/android
sudo tee /tmp/debzip/META-INF/com/google/android/update-binary >/dev/null <<'EOF'
#!/sbin/sh
OUTFD="$2"
ZIP="$3"
ui_print() { echo "ui_print $1" > /proc/self/fd/"$OUTFD"; }
set -e
exec >/tmp/debian-install.log 2>&1
ui_print "Installing Debian whyred BUILD __BUILD__"
mkdir -p /tmp/debinstall
unzip -o "$ZIP" -d /tmp/debinstall
mkdir -p /lib
cp /tmp/debinstall/chroot/lib/ld-musl-aarch64.so.1 /lib/ld-musl-aarch64.so.1
chmod 755 /lib/ld-musl-aarch64.so.1
ui_print "Flashing boot.img..."
dd if=/tmp/debinstall/boot.img of=/dev/block/bootdevice/by-name/boot bs=1048576
ui_print "Formatting userdata..."
umount /data 2>/dev/null || true
umount /dev/block/bootdevice/by-name/userdata 2>/dev/null || true
LD_LIBRARY_PATH=/tmp/debinstall/chroot/lib /tmp/debinstall/chroot/bin/mkfs.ext4 -F -L debian_root /dev/block/bootdevice/by-name/userdata
mkdir -p /tmp/debianroot
mount -t ext4 -rw /dev/block/bootdevice/by-name/userdata /tmp/debianroot
ui_print "Extracting rootfs..."
LD_LIBRARY_PATH=/tmp/debinstall/chroot/lib /tmp/debinstall/chroot/bin/tar -xzf /tmp/debinstall/rootfs.tar.gz -C /tmp/debianroot
sync
ui_print "Done. Reboot."
EOF
sudo sed -i "s/__BUILD__/${BUILD_NO}/" /tmp/debzip/META-INF/com/google/android/update-binary
sudo chmod 755 /tmp/debzip/META-INF/com/google/android/update-binary
sudo cp /tmp/debian/boot/boot.img /tmp/debzip/boot.img
sudo cp /tmp/pmos/rootfs.tar.gz /tmp/debzip/rootfs.tar.gz
sudo cp -a /tmp/pmos/chroot /tmp/debzip/chroot
sudo sh -c 'echo "Debian whyred BUILD ${BUILD_NO}" > /tmp/debzip/BUILD.txt'
cd /tmp/debzip
unzip -l /tmp/debian-whyred.zip 2>/dev/null || true
zip -q -r "/tmp/debian-whyred-v${BUILD_NO}.zip" .
unzip -l "/tmp/debian-whyred-v${BUILD_NO}.zip" | grep -E 'BUILD.txt|chroot/bin/mkfs.ext4'

TAG="debian-whyred-v${BUILD_NO}"
gh release create "$TAG" "/tmp/debian-whyred-v${BUILD_NO}.zip" --repo Dmr255/pmos-whyred \
  --title "Debian XFCE whyred" \
  --notes "Debian bookworm arm64 + XFCE4, pmOS kernel 7.2.15-sdm660. Flash from OrangeFox. User: user / 147147."
