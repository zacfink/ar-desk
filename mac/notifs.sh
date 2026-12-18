#!/bin/sh
# Latest from Messages, Mail and GitHub, one line each, for AR Desk's Notifications card (deskcast runs this every 30 s).
# Each source prints nothing if it can't be read, so the card just shows fewer lines.
cut60() { tr '\n\r' '  ' | cut -c1-60; }
m=$(sqlite3 -readonly "$HOME/Library/Messages/chat.db" "select coalesce(h.id,'?') || ': ' || m.text from message m left join handle h on h.ROWID=m.handle_id where m.is_from_me=0 and m.text is not null order by m.date desc limit 1" 2>/dev/null | cut60)
[ -n "$m" ] && echo "Messages · $m"
# unread count only: asking Mail for subjects scans the whole inbox and can hang
a=$(perl -e 'alarm 5; exec @ARGV' osascript -e 'tell application "Mail" to if it is running then return (unread count of inbox) as text' 2>/dev/null)
[ "$a" = "0" ] && a=""
[ -n "$a" ] && a="$a unread"
[ -n "$a" ] && echo "Mail · $a"
g=$(perl -e 'alarm 8; exec @ARGV' env PATH=/opt/homebrew/bin:/usr/local/bin:$PATH gh api notifications --jq '.[0] | .repository.name + ": " + .subject.title' 2>/dev/null | cut60)
[ -n "$g" ] && echo "GitHub · $g"
exit 0
