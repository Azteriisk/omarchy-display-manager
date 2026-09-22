# Maintainer: Azteriisk <https://github.com/Azteriisk>
pkgname=omarchy-plugin-display-manager-git
pkgver=1.2.0
pkgrel=1
pkgdesc="Interactive visual display manager, multi-monitor mirror/extend setup & positioning extension for Omarchy Linux"
arch=('any')
url="https://github.com/Azteriisk/omarchy-display-manager"
license=('MIT')
depends=('hyprland' 'quickshell' 'python')
makedepends=('git')
provides=('omarchy-plugin-display-manager')
conflicts=('omarchy-plugin-display-manager')
_commit="ae7cda1ad579226403d0bb115b3779e45fa47efa"
source=("${pkgname}::git+https://github.com/Azteriisk/omarchy-display-manager.git#commit=${_commit}")
sha256sums=('SKIP')

pkgver() {
  cd "$srcdir/${pkgname}"
  if tag=$(git describe --long --tags --abbrev=7 2>/dev/null); then
    echo "$tag" | sed 's/^v//;s/\([^-]*-g\)/r\1/;s/-/./g'
  else
    printf "1.2.0.r%s.%s\n" "$(git rev-list --count HEAD)" "$(git rev-parse --short=7 HEAD)"
  fi
}

package() {
  cd "$srcdir/${pkgname}"

  install -dm755 "$pkgdir/usr/share/omarchy/plugins/azterisk.display-manager"
  cp -a manifest.json Panel.qml Model.js scripts install.sh uninstall.sh README.md "$pkgdir/usr/share/omarchy/plugins/azterisk.display-manager/"

  install -dm755 "$pkgdir/usr/bin"
  ln -sf "/usr/share/omarchy/plugins/azterisk.display-manager/scripts/omarchy-display-apply" "$pkgdir/usr/bin/omarchy-display-apply"

  install -Dm644 LICENSE "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
}
