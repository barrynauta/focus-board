#!/bin/zsh
# Focus Board plugin: Wikimedia Commons picture of the day, as a card at the top of the Today tab.
#
# Free, no account or key. Fetches once a day and keeps the picture in $FOCUSBOARD_CACHE.
# Option "lang" (default en): the Wikipedia language whose daily feed is used.
# Prints a card: {"title", "subtitle" (author and licence), "image" (local file), "link" (the file page)}.
setopt err_exit pipe_fail
cache=${FOCUSBOARD_CACHE:-${TMPDIR:-/tmp}/focusboard-daily-image}
lang=${FOCUSBOARD_OPTION_LANG:-en}
day=$(date +%Y/%m/%d) stamp=$(date +%Y-%m-%d)
mkdir -p "$cache"
card="$cache/card-$stamp.json"
if [[ -s $card && -z $FOCUSBOARD_FORCE ]]; then cat "$card"; exit 0; fi

ua="FocusBoard-daily-image/1.0"
feed="$cache/feed.json"
curl -fsS --max-time 20 -A "$ua" -o "$feed" "https://api.wikimedia.org/feed/v1/wikipedia/$lang/featured/$day"
get() { plutil -extract "image.$1" raw -o - "$feed" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g; s/ *$//' }
thumb=$(get thumbnail.source)
[[ -n $thumb ]] || { echo "no picture of the day today" >&2; exit 1; }

# the thumbnail is 960 px wide, sharp enough for the 416 pt banner on a Retina screen
pic="$cache/picture-$stamp.jpg"
curl -fsS --max-time 30 -A "$ua" -o "$pic" "$thumb"

# a short title: the description, else the file name without "File:" and the extension
title=$(get description.text)
[[ -n $title ]] || title=$(get title | sed -E 's/^File://; s/\.[A-Za-z0-9]+$//; s/_/ /g')
(( ${#title} > 140 )) && title="${title[1,137]}..."
artist=$(get artist.text | sed -E 's/\.$//')
licence=$(get license.type)
subtitle="Picture of the day${artist:+ · $artist}${licence:+ · $licence}"
link=$(get file_page)

# build the JSON with plutil, so quotes and accents need no escaping
rm -f "$card.plist"
plutil -create xml1 "$card.plist"
plutil -insert title -string "$title" "$card.plist"
plutil -insert subtitle -string "$subtitle" "$card.plist"
plutil -insert image -string "$pic" "$card.plist"
[[ -n $link ]] && plutil -insert link -string "$link" "$card.plist"
plutil -convert json -o "$card" "$card.plist"
rm -f "$card.plist"
# keep a week of pictures
find "$cache" -name 'picture-*.jpg' -mtime +7 -delete; find "$cache" -name 'card-*.json' -mtime +7 -delete
cat "$card"
