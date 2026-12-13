#!/bin/bash
# Writes the Sparkle feed that tells installed copies about a release, signing the disk image with the
# private key in SPARKLE_PRIVATE_KEY: scripts/make-appcast.sh 1.1.0 AppHop-1.1.0.dmg notes.md > appcast.xml
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$1"
DMG="$2"
NOTES="$3"
REPO="https://github.com/LucaPon/apphop"

SIGN_UPDATE=$(find .build/artifacts -path "*/bin/sign_update" -type f | head -1)
ENCLOSURE_SIGNATURE=$(printf '%s' "$SPARKLE_PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - "$DMG")
MINIMUM_SYSTEM=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)
NOTES_HTML=$(sed -n -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/\*\*//g' -e 's/`//g' -e 's/^- \(.*\)$/<li>\1<\/li>/p' "$NOTES")

cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>AppHop</title>
        <item>
            <title>AppHop $VERSION</title>
            <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
            <sparkle:version>$VERSION</sparkle:version>
            <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$MINIMUM_SYSTEM</sparkle:minimumSystemVersion>
            <sparkle:fullReleaseNotesLink>$REPO/releases/tag/v$VERSION</sparkle:fullReleaseNotesLink>
            <description><![CDATA[<ul>$NOTES_HTML</ul>]]></description>
            <enclosure url="$REPO/releases/download/v$VERSION/$(basename "$DMG")" type="application/octet-stream" $ENCLOSURE_SIGNATURE/>
        </item>
    </channel>
</rss>
XML
