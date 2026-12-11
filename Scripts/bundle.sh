#!/bin/bash
# Builds Krylo.app without Xcode: SwiftPM produces the binary, this script
# assembles the bundle around it and signs it — ad-hoc by default, with a
# Developer ID when CODESIGN_IDENTITY names one.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-release}"
APP="$ROOT/build/Krylo.app"
source "$ROOT/Scripts/sdk.sh"
# The version is the last merged pull request: 0.14 is "everything up to #14".
# Read from the history, so nobody has to remember to bump it. Without git
# (a source zip) it falls back to Scripts/version.
PR="$(git -C "$ROOT" log --merges --first-parent -1 --format=%s 2>/dev/null \
    | sed -n 's/^Merge pull request #\([0-9][0-9]*\).*/\1/p' || true)"
if [ -n "$PR" ]; then
    VERSION="0.$PR"
else
    VERSION="$(sed -n 's/^VERSION=//p' "$ROOT/Scripts/version" 2>/dev/null || echo 0.1.0)"
fi
# Which build exactly: the number of commits grows with every merge (macOS
# wants a build number that only goes up), the hash names the commit, and a
# "+" says the tree had changes nobody committed.
BUILD="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 0)"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
git -C "$ROOT" diff --quiet HEAD 2>/dev/null || COMMIT="$COMMIT+"
echo "==> Krylo $VERSION (build $BUILD, $COMMIT)"

echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG" --package-path "$ROOT"
BIN="$(swift build -c "$CONFIG" --package-path "$ROOT" --show-bin-path)/Krylo"

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Krylo"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Krylo</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key>
    <array><string>en</string><string>ru</string><string>uk</string></array>
    <key>CFBundleDisplayName</key><string>Krylo</string>
    <key>CFBundleIdentifier</key><string>com.prspkn.krylo</string>
    <key>CFBundleExecutable</key><string>Krylo</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>KryloCommit</key><string>$COMMIT</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSSupportsAutomaticTermination</key><false/>
    <key>NSSupportsSuddenTermination</key><false/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Krylo читает название текущего трека и управляет воспроизведением в Apple Music и Spotify, а также показывает входящие письма из приложения «Почта».</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Krylo показывает ближайшие встречи и кнопку подключения к ним.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>Krylo показывает ближайшие встречи и кнопку подключения к ним.</string>
    <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# Таблицы строк кладутся прямо в бандл, а не через ресурсы SwiftPM: бандл здесь
# собирается вручную, и .lproj рядом с исполняемым файлом — то, где их ищет сама
# macOS. Язык она выбирает потом сама, по списку предпочитаемых у пользователя.
echo "==> локализации"
for lproj in "$ROOT"/Resources/*.lproj; do
    [ -d "$lproj" ] || continue
    cp -R "$lproj" "$APP/Contents/Resources/"
    echo "    $(basename "$lproj")"
done

# Now Playing helper. Built here rather than by SwiftPM because it is not linked
# into the app: it is loaded into /usr/bin/perl at runtime. See helper.m.
echo "==> building Now Playing helper"
clang -dynamiclib -fobjc-arc -O2 \
    -mmacosx-version-min=15.0 \
    -framework Foundation \
    -o "$APP/Contents/Resources/libkrylomedia.dylib" \
    "$ROOT/Sources/KryloMediaHelper/helper.m"

# Подпись. Кем — решает CODESIGN_IDENTITY: пусто или «-» — ad-hoc, как для
# любой локальной сборки; «Developer ID Application: …» — настоящая, с
# hardened runtime и отметкой времени, как для релиза. Ключ и сертификат
# в скрипте не живут, они в связке ключей того, кто выпускает, или в
# секретах раннера (см. docs/signing.md).
#
# Между ними — личный сертификат «Krylo Local», если он есть в связке ключей
# (как его сделать — README, «Постоянная подпись»). Ad-hoc-подпись при каждой
# сборке новая, и TCC считает каждую сборку новым приложением: запись экрана,
# Универсальный доступ и Календарь приходится выдавать заново. Подпись
# постоянным сертификатом macOS узнаёт и после пересборки. Подписывает он так
# же, как ad-hoc, — без hardened runtime и отметки времени (см. #20 ниже).
IDENTITY="${CODESIGN_IDENTITY:--}"
LOCAL_IDENTITY="Krylo Local"
SIGN_LOCAL=""
if [ "$IDENTITY" = "-" ] && security find-identity -p codesigning 2>/dev/null | grep -q "\"$LOCAL_IDENTITY\""; then
    SIGN_LOCAL=1
fi
if [ -n "$SIGN_LOCAL" ]; then
    echo "==> signing with the local certificate \"$LOCAL_IDENTITY\""
elif [ "$IDENTITY" = "-" ]; then
    echo "==> ad-hoc signing (permissions reset on every build — see README, «Постоянная подпись»)"
else
    echo "==> signing as $IDENTITY"
fi

# Расширенные атрибуты снимаются первыми. iCloud вешает на файлы
# com.apple.FinderInfo, а codesign отказывается подписывать что-либо с ним —
# «resource fork, Finder information, or similar detritus not allowed». Папка
# «Рабочий стол» синхронизируется с iCloud у многих по умолчанию, так что клон
# репозитория там перестает подписываться, стоило его туда перенести.
xattr -cr "$APP"

# Сначала вложенное, потом бандл, и без --deep: Apple объявила его устаревшим,
# он подписывает вложенное теми же условиями, что и бандл, и молча пропускает
# часть случаев. Подпись бандла запечатывает Resources целиком, dylib в том
# числе: подменённый хелпер с настоящей подписью не пройдёт Gatekeeper, и
# отдельная сверка хеша из #1 становится не нужна.
#
# Hardened runtime — только с настоящей подписью. Связка «ad-hoc + runtime +
# чужой perl» ломала Now Playing без единого сообщения (#20), а даёт она
# ad-hoc-сборке ничего: нотаризовать её всё равно нельзя.
#
# Ошибка не глушится и не понижается до предупреждения. Раньше отказ печатал
# мягкую строку и возвращал ноль: скрипт доходил до «done», а в build лежал
# бандл, про который codesign говорит «code object is not signed at all».
# Заметить это можно было только по возвращающимся запросам TCC — то есть у
# того, кто уже поставил приложение.
if [ -n "$SIGN_LOCAL" ]; then
    codesign --force --sign "$LOCAL_IDENTITY" "$APP/Contents/Resources/libkrylomedia.dylib"
    codesign --force --sign "$LOCAL_IDENTITY" "$APP"
elif [ "$IDENTITY" = "-" ]; then
    codesign --force --sign - "$APP/Contents/Resources/libkrylomedia.dylib"
    codesign --force --sign - "$APP"
else
    codesign --force --timestamp --sign "$IDENTITY" \
        "$APP/Contents/Resources/libkrylomedia.dylib"
    codesign --force --timestamp --options runtime \
        --entitlements "$ROOT/Resources/Krylo.entitlements" \
        --sign "$IDENTITY" "$APP"
fi || {
    echo "!!! codesign не смог подписать бандл — см. вывод выше" >&2
    exit 1
}
codesign --verify --strict --deep "$APP" || {
    echo "!!! подпись не прошла проверку" >&2
    exit 1
}

echo "==> done: $APP"
