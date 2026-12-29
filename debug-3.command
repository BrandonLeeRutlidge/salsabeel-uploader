#!/bin/bash
# Checks the uploader works on this Mac, with test folders and a test "Google Drive" folder on this
# Mac. The installer runs it at the end. It needs no Google sign-in, and it changes nothing else.
cd "$(dirname "$0")" || exit 1
RCLONE=""
for p in "$HOME/Library/Application Support/SalsabeelLiveUploader/bin/rclone" "$(command -v rclone || true)" \
         /opt/homebrew/bin/rclone /usr/local/bin/rclone; do
    if [ -n "$p" ] && [ -x "$p" ]; then RCLONE="$p"; break; fi
done
if [ -z "$RCLONE" ]; then echo "rclone is not set up yet: run \"Fix Salsabeel uploader\" first."; exit 1; fi

ROOT=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/salsabeel-uploader-test.XXXXXX")" && pwd -P)   # real path: /var is /private/var on a Mac
trap 'rm -rf "$ROOT"' EXIT
REC="$ROOT/Recordings"
DRIVE="$ROOT/Google Drive/Salsabeel lives"
mkdir -p "$REC" "$DRIVE" "$ROOT/app"
# Nothing in this test can reach this Mac's screen or speakers (18 Dec: a real "Clock in" showed while the fixer ran it):
# each folder on the PATH that holds osascript, afplay, open or say is swapped for a copy without them, as on Linux.
newpath=""; oldifs=$IFS; IFS=:
for d in $PATH; do
    IFS=$oldifs
    if [ -n "$d" ] && { [ -e "$d/osascript" ] || [ -e "$d/osacompile" ] || [ -e "$d/afplay" ] || [ -e "$d/open" ] || [ -e "$d/say" ]; }; then
        m="$ROOT/path/$(printf '%s' "$d" | tr '/' '_')"; mkdir -p "$m"
        for c in "$d"/*; do
            n=${c##*/}
            case "$n" in osascript|osacompile|afplay|open|say) continue ;; esac
            if [ -x "$c" ] && [ ! -d "$c" ]; then ln -s "$c" "$m/$n"; fi
        done
        d=$m
    fi
    newpath="${newpath:+$newpath:}$d"; IFS=:
done
IFS=$oldifs; export PATH="$newpath"
export SALSABEEL_UPLOADER_DIR="$ROOT/app" SALSABEEL_UPLOADER_LOG="$ROOT/test.log"
export SALSABEEL_UPLOADER_TEMPLATE="$PWD/status-page.html"
export HOME="$ROOT/home"                          # its backup copy and background job file stay in the test folder
export SALSABEEL_UPLOADER_RECORDER="fakerec$$x"  # only the test's pretend LIVE Studio counts, never the real one
export SALSABEEL_UPLOADER_ALL_OFF=off           # (switched off by default since 2 Dec; one check below tests that)
export SALSABEEL_UPLOADER_ON_SCREEN=on          # (nothing on screen by default since 16 Dec; checks below test that)
export SALSABEEL_UPLOADER_ONLY_NEW=off          # (only new recordings by default since 16 Dec; checks below test that)
export SALSABEEL_UPLOADER_BOOKINGS=off          # (booked recordings only by default since 16 Dec; checks below test that)
export SALSABEEL_UPLOADER_MIN_LIVE_MB=0           # the test videos are tiny; one check below sets a size
export SALSABEEL_UPLOADER_NO_WATCH=1                 # the live watcher off, except where it is tested
printf '#!/bin/bash\necho "$*" >> "%s"\n' "$ROOT/launchctl-calls" > "$ROOT/fake-launchctl"; chmod +x "$ROOT/fake-launchctl"
export SALSABEEL_UPLOADER_LAUNCHCTL="$ROOT/fake-launchctl"   # never starts a real background job
export SALSABEEL_UPLOADER_TEST=1                  # it may follow recordings in temporary folders (where this test works)
export SALSABEEL_UPLOADER_LIVE_UPLOAD=on              # the during-a-live checks (shipped off since 1 Dec; one check below)
export SALSABEEL_UPLOADER_PING="$ROOT/fake-ping" SALSABEEL_UPLOADER_PING_HOSTS=testhost   # never the real internet
mkdir -p "$HOME"
cat > "$ROOT/fake-ping" <<EOF
#!/bin/bash
# A pretend ping: each call takes the next "delay lost" line from ping-seq (the last one repeats).
f="$ROOT/ping-seq"; v="20 0"
if [ -s "\$f" ]; then
    v=\$(head -n 1 "\$f")
    if [ "\$(wc -l < "\$f")" -gt 1 ]; then tail -n +2 "\$f" > "\$f.n"; mv -f "\$f.n" "\$f"; fi
fi
set -- \$v
for i in 1 2 3 4 5; do [ "\$i" -le "\${2:-0}" ] || echo "64 bytes from 10.0.0.1: icmp_seq=\$i ttl=57 time=\$1 ms"; done
EOF
chmod +x "$ROOT/fake-ping"
printf '#!/bin/bash\necho opened >> "%s"\n' "$ROOT/opened" > "$ROOT/fake-open"; chmod +x "$ROOT/fake-open"
export SALSABEEL_UPLOADER_OPEN="$ROOT/fake-open"     # count the times the status page would pop up
PAGE="$ROOT/app/Salsabeel live uploader.html"
opened() { [ -f "$ROOT/opened" ] && wc -l < "$ROOT/opened" | tr -d ' ' || echo 0; }
setup() {   # destination [extra config lines]
    printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=""\n' "$REC" "$1" "$RCLONE" > "$ROOT/app/config.sh"
    if [ $# -gt 1 ]; then printf '%s\n' "$2" >> "$ROOT/app/config.sh"; fi
}
sha() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1"; else sha256sum "$1"; fi | cut -d' ' -f1; }
ago() {   # touch a file so it was last changed $2 minutes ago
    local t=$(( $(date +%s) - $2 * 60 ))
    if [ "$(uname)" = "Darwin" ]; then touch -t "$(date -r "$t" +%Y%m%d%H%M.%S)" "$1"; else touch -d "@$t" "$1"; fi
}
agos() {   # the same, in seconds
    local t=$(( $(date +%s) - $2 ))
    if [ "$(uname)" = "Darwin" ]; then touch -t "$(date -r "$t" +%Y%m%d%H%M.%S)" "$1"; else touch -d "@$t" "$1"; fi
}
fails=0
check() { if eval "$2"; then echo "  ok    $1"; else echo "  FAIL  $1"; fails=$((fails + 1)); fi; }
count() { find "$1" -maxdepth 1 -type f -name "$2" | wc -l | tr -d ' '; }
fsize_of() { if [ "$(uname)" = "Darwin" ]; then stat -f %z "$1"; else stat -c %s "$1"; fi; }
mtime_of() { if [ "$(uname)" = "Darwin" ]; then stat -f %m "$1"; else stat -c %Y "$1"; fi; }
NOTE="$DRIVE/Uploader checks/Mac status.txt"
now_is() { grep -qxF "Now:                $2" "$1"; }   # note "sentence": the note's Now: line, word for word

echo "Salsabeel live uploader: self-test"
head -c 4096 /dev/zero > "$REC/record_finished.mp4";  ago "$REC/record_finished.mp4" 10
head -c 4096 /dev/zero > "$REC/record_live.mp4";      ago "$REC/record_live.mp4" 10
head -c 4096 /dev/zero > "$REC/record_just_stopped.mov"; agos "$REC/record_just_stopped.mov" 100
echo "notes" > "$REC/notes.txt"
mkdir -p "$REC/Ready to upload"; echo x > "$REC/Ready to upload/.DS_Store"

exec 3>>"$REC/record_live.mp4"          # held open, as LIVE Studio does while it records
setup "$DRIVE"
bash ./upload-lives.sh
exec 3>&-

check "a finished recording reaches Google Drive with a date-and-time name" \
      '[ "$(count "$DRIVE" "Salsabeel live ????-??-?? ??-??.mp4")" = 1 ]'
check "it is gone from the recording folder" '[ ! -e "$REC/record_finished.mp4" ]'
check "a recording still in progress is left alone" '[ -e "$REC/record_live.mp4" ]'
check "a recording that only just stopped waits a few minutes" '[ -e "$REC/record_just_stopped.mov" ]'
check "a file that is not a video is left alone" '[ -e "$REC/notes.txt" ]'
check "hidden Mac files are not uploaded" '[ "$(count "$DRIVE" ".*")" = 0 ]'
check "the status page popped up when the live finished" '[ "$(opened)" = 1 ]'
check "the status page ends on \"done\" and stops refreshing" \
      'grep -q "The live is in Google Drive" "$PAGE" && ! grep -q "http-equiv=\"refresh\"" "$PAGE"'
rm -f "$REC/record_live.mp4"            # the "live" has stopped; clear it so the counts below stay simple

head -c 4096 /dev/zero > "$REC/again_a.mp4"; ago "$REC/again_a.mp4" 10
head -c 4096 /dev/zero > "$REC/again_b.mp4"; ago "$REC/again_b.mp4" 10
printf '[offline]\ntype = http\nurl = http://127.0.0.1:9/\n' > "$ROOT/offline.conf"
setup "offline:Salsabeel lives"   # signed in, but Google Drive can't be reached
rm -f "$ROOT/app/status-sent"
RCLONE_CONFIG="$ROOT/offline.conf" bash ./upload-lives.sh 2>/dev/null
check "when the upload fails, the recordings wait in \"Ready to upload\"" \
      '[ "$(count "$REC/Ready to upload" "Salsabeel live *.mp4")" = 2 ]'
check "the page says it is waiting, tells them to leave the Mac on, and keeps refreshing" \
      'grep -q "Waiting for the internet" "$PAGE" && grep -q "leave the Mac on" "$PAGE" && grep -q "http-equiv=\"refresh\"" "$PAGE"'
check "offline: the note's Now line says \"Waiting for the internet\"" \
      'now_is "$ROOT/app/Mac status.txt" "Waiting for the internet"'
setup "$DRIVE"
bash ./upload-lives.sh; bash ./upload-lives.sh             # one file per run, oldest first
check "the next tries upload them, one at a time, and two recordings never share a name" \
      '[ "$(count "$DRIVE" "Salsabeel live *.mp4")" = 3 ] && [ "$(count "$REC/Ready to upload" "*.mp4")" = 0 ]'
check "a retry does not pop the page up again (it is already open)" '[ "$(opened)" = 2 ]'
echo stale > "$ROOT/app/page-opened-boot"; head -c 4096 /dev/zero > "$REC/Ready to upload/after-restart.mp4"
bash ./upload-lives.sh
check "after a restart mid-upload, the page pops up again" '[ "$(opened)" = 3 ]'

check "a status note for Brandon is in Google Drive, with the end of the log" \
      'grep -q "Waiting to upload:  0" "$DRIVE/Uploader checks/Mac status.txt" && grep -q "Uploading" "$DRIVE/Uploader checks/Mac status.txt"'
check "the note has a Now line straight after Sent, padded like the rest: \"Nothing to upload\"" \
      'grep -A1 "^Sent: " "$NOTE" | tail -n 1 | grep -qx "Now:                Nothing to upload"'
agos "$ROOT/app/status-sent" 360
bash ./upload-lives.sh
check "nothing happening: the note waits 30 minutes (not sent again after 6)" \
      '[ "$(mtime_of "$ROOT/app/status-sent")" -lt $(( $(date +%s) - 300 )) ]'

# Looking after itself
rm -rf "$REC"
bash ./upload-lives.sh
check "if someone moves or deletes the recording folder, it is made again" '[ -d "$REC" ]'
mkdir -p "$REC/2026-11-11"; head -c 4096 /dev/zero > "$REC/2026-11-11/nested.mp4"; ago "$REC/2026-11-11/nested.mp4" 10
bash ./upload-lives.sh
check "a recording saved in a folder inside the recording folder is uploaded too" '[ ! -e "$REC/2026-11-11/nested.mp4" ] && [ "$(count "$DRIVE" "Salsabeel live *.mp4")" = 4 ]'
head -c 4096 /dev/zero > "$REC/old-holiday-video.mp4"; ago "$REC/old-holiday-video.mp4" 600
setup "$DRIVE" "ONLY_NEW_SINCE=$(( $(date +%s) - 3600 ))"
bash ./upload-lives.sh
check "with ONLY_NEW_SINCE, older videos already in the folder are left alone" '[ -e "$REC/old-holiday-video.mp4" ]'
rm -f "$REC/old-holiday-video.mp4"

# Updates from Brandon (a test "website" folder, read with curl's file://)
SITE="$ROOT/site"; mkdir -p "$SITE"
publish() {   # make a version on the test site: $1 = what the new script says when it runs
    sed "s|^set -u\$|set -u; echo \"$1\" >> \"$ROOT/ran\"|" upload-lives.sh > "$SITE/upload-lives.sh"
    cp status-page.html "$SITE/status-page.html"
    { echo "version $1"; for n in upload-lives.sh status-page.html; do echo "$(sha "$SITE/$n")  $n"; done; } > "$SITE/manifest.txt"
}
installed() { cp upload-lives.sh status-page.html "$ROOT/app/"; echo v0 > "$ROOT/app/VERSION"; rm -f "$ROOT/app/update-checked"; }
installed; setup "$DRIVE" "UPDATE_URL=file://$SITE"; publish v1
bash "$ROOT/app/upload-lives.sh"; bash "$ROOT/app/upload-lives.sh"
check "a new version on the website is picked up, and runs from the next minute" \
      '[ "$(cat "$ROOT/app/VERSION")" = v1 ] && [ "$(cat "$ROOT/ran" 2>/dev/null)" = v1 ]'
check "it is checked for every 10 minutes, not every minute" \
      '[ -f "$ROOT/app/update-checked" ] && publish v2 && agos "$ROOT/app/update-checked" 540 && bash "$ROOT/app/upload-lives.sh" && [ "$(cat "$ROOT/app/VERSION")" = v1 ] &&
       agos "$ROOT/app/update-checked" 610 && bash "$ROOT/app/upload-lives.sh" && [ "$(cat "$ROOT/app/VERSION")" = v2 ]'
installed; publish v3; echo "# changed after the manifest was made" >> "$SITE/upload-lives.sh"
bash "$ROOT/app/upload-lives.sh"
check "a download that does not match its checksum is not used" '[ "$(cat "$ROOT/app/VERSION")" = v0 ] && cmp -s upload-lives.sh "$ROOT/app/upload-lives.sh"'
installed; publish v4; printf 'if then\n' >> "$SITE/upload-lives.sh"
{ echo "version v4"; for n in upload-lives.sh status-page.html; do echo "$(sha "$SITE/$n")  $n"; done; } > "$SITE/manifest.txt"
bash "$ROOT/app/upload-lives.sh"
check "a broken script is not used, even with the right checksum" '[ "$(cat "$ROOT/app/VERSION")" = v0 ] && cmp -s upload-lives.sh "$ROOT/app/upload-lives.sh"'
installed; rm -rf "$SITE"; bash "$ROOT/app/upload-lives.sh"; status=$?
check "no website (offline): it carries on as it is" '[ "$status" = 0 ] && [ "$(cat "$ROOT/app/VERSION")" = v0 ]'
# Putting itself back when things are moved or deleted
setup "$DRIVE"; cp upload-lives.sh status-page.html "$ROOT/app/"
JOB="$HOME/Library/LaunchAgents/com.salsabeel.live-uploader.plist"
bash "$ROOT/app/upload-lives.sh"
check "it keeps a hidden backup copy, and writes its background job file" \
      '[ -f "$HOME/.salsabeel-uploader/upload-lives.sh" ] && [ -f "$HOME/.salsabeel-uploader/config.sh" ] && grep -q "<string>-c</string>" "$JOB"'
rm -f "$ROOT/app/config.sh"
bash "$ROOT/app/upload-lives.sh"
check "its settings file deleted: put back from the backup" 'grep -q "^WATCH_DIR=" "$ROOT/app/config.sh"'
rm -f "$JOB"
bash "$ROOT/app/upload-lives.sh"
check "the background job file deleted: written again" '[ -f "$JOB" ]'
boot=$(awk '/<string>-c<\/string>/ { on = 1; next } on && /<\/array>/ { on = 0 } on' "$JOB" |
       sed -e '1s/^ *<string>//' -e '$s/<\/string>$//' -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g')
rm -rf "$ROOT/app"
head -c 4096 /dev/zero > "$REC/after_folder_deleted.mp4"; ago "$REC/after_folder_deleted.mp4" 10
bash -c "$boot"
check "its whole folder deleted: the background job puts it back and carries on uploading" \
      '[ -f "$ROOT/app/upload-lives.sh" ] && [ -f "$ROOT/app/config.sh" ] && [ ! -e "$REC/after_folder_deleted.mp4" ]'

printf '[testdrive]\ntype = alias\nremote = %s\n' "$ROOT/Google Drive" > "$ROOT/rclone.conf"
export RCLONE_CONFIG="$ROOT/rclone.conf"
setup "testdrive:Salsabeel lives"
bash "$ROOT/app/upload-lives.sh"
check "the Google sign-in is in the backup copy" 'grep -q "^\[testdrive\]" "$HOME/.salsabeel-uploader/rclone.conf"'
rm -f "$ROOT/rclone.conf"
head -c 4096 /dev/zero > "$REC/after_signin_lost.mp4"; ago "$REC/after_signin_lost.mp4" 10
bash "$ROOT/app/upload-lives.sh"
check "the Google sign-in deleted: put back, and uploads carry on" \
      'grep -q "^\[testdrive\]" "$ROOT/rclone.conf" && [ ! -e "$REC/after_signin_lost.mp4" ]'
unset RCLONE_CONFIG
setup "$DRIVE"

mkdir -p "$ROOT/fakerec$$x" "$ROOT/elsewhere"
printf '#!/bin/bash\nexec 3>>"%s"\nwhile :; do sleep 1 3>&-; done\n' "$ROOT/elsewhere/live.mp4" > "$ROOT/fakerec$$x/rec"
bash "$ROOT/fakerec$$x/rec" & recpid=$!
sleep 1; head -c 4096 /dev/zero >> "$ROOT/elsewhere/live.mp4"   # (growing: written just now)
bash "$ROOT/app/upload-lives.sh"
check "LIVE Studio recording somewhere else: it notices, and leaves it alone while it records" \
      'grep -qxF "$ROOT/elsewhere/live.mp4" "$ROOT/app/following" && [ -e "$ROOT/elsewhere/live.mp4" ]'
kill "$recpid"; wait "$recpid" 2>/dev/null; sleep 1; ago "$ROOT/elsewhere/live.mp4" 10
bash "$ROOT/app/upload-lives.sh"
check "once that recording stops, it is uploaded too" '[ ! -e "$ROOT/elsewhere/live.mp4" ] && [ ! -s "$ROOT/app/following" ]'

# Scene media LIVE Studio merely holds open (an intro clip, a looping background) is not a live
mkdir -p "$ROOT/scene"; head -c 4096 /dev/zero > "$ROOT/scene/intro.mp4"; ago "$ROOT/scene/intro.mp4" 30
printf '#!/bin/bash\nexec 3<"%s"\nwhile :; do sleep 1 3>&-; done\n' "$ROOT/scene/intro.mp4" > "$ROOT/fakerec$$x/rec"
bash "$ROOT/fakerec$$x/rec" & recpid=$!; sleep 1
head -c 4096 /dev/zero > "$REC/during_break.mp4"; ago "$REC/during_break.mp4" 10
before=$(count "$DRIVE" "Salsabeel live *.mp4"); : > "$ROOT/test.log"
bash "$ROOT/app/upload-lives.sh"
check "LIVE Studio holding a still video open (scene media, in a break) is not a live: it uploads at full speed" \
      '[ "$(count "$DRIVE" "Salsabeel live *.mp4")" = $((before + 1)) ] && ! grep -qE "Live started|A live is" "$ROOT/test.log" && ! grep -qF intro.mp4 "$ROOT/app/following" 2>/dev/null && [ -e "$ROOT/scene/intro.mp4" ]'
kill "$recpid"; wait "$recpid" 2>/dev/null

MOVED="$HOME/Movies/Old stuff/Salsabeel lives/Recordings/Ready to upload"
mkdir -p "$MOVED" "$HOME/Desktop/Salsabeel lives/Recordings"
head -c 4096 /dev/zero > "$MOVED/Salsabeel live 2026-11-08 18-02.mp4"; ago "$MOVED/Salsabeel live 2026-11-08 18-02.mp4" 10
head -c 4096 /dev/zero > "$HOME/Desktop/Salsabeel lives/Recordings/x.mp4"; ago "$HOME/Desktop/Salsabeel lives/Recordings/x.mp4" 10
rm -f "$ROOT/app/moved-checked"; before=$(count "$DRIVE" "Salsabeel live *.mp4")
bash "$ROOT/app/upload-lives.sh"
check "a moved \"Salsabeel lives\" folder: what was left in it is uploaded" \
      '[ ! -e "$MOVED/Salsabeel live 2026-11-08 18-02.mp4" ] && [ "$(count "$DRIVE" "Salsabeel live *.mp4")" -gt "$before" ]'
check "it never looks in Desktop, Documents or Downloads by itself (so macOS never asks)" \
      '[ -e "$HOME/Desktop/Salsabeel lives/Recordings/x.mp4" ]'

# A live on: uploads wait, and an upload already running stops
head -c 4096 /dev/zero > "$REC/finished_earlier.mp4"; ago "$REC/finished_earlier.mp4" 10
head -c 4096 /dev/zero > "$REC/live_now.mp4"            # being written right now
before=$(count "$DRIVE" "Salsabeel live *.mp4")
rm -f "$ROOT/app/status-sent"
check "shipped with uploading during a live OFF (Brandon, 1 Dec: bandwidth on the lives): it waits for the live to end" \
      'grep -qxF "LIVE_UPLOAD=\"\${SALSABEEL_UPLOADER_LIVE_UPLOAD:-off}\"" "$ROOT/app/upload-lives.sh"'
setup "$DRIVE" 'LIVE_UPLOAD=off'
bash "$ROOT/app/upload-lives.sh"
check "LIVE_UPLOAD=off: while a live is recording, nothing uploads (the stream keeps the internet)" \
      '[ "$(count "$DRIVE" "Salsabeel live *.mp4")" = "$before" ] && [ "$(count "$REC/Ready to upload" "*.mp4")" = 1 ] && [ -f "$ROOT/app/paused" ]'
check "a live on: the note says \"A live is on: 1 upload waits until it stops\"" \
      'now_is "$NOTE" "A live is on: 1 upload waits until it stops"'
agos "$ROOT/app/status-sent" 360; head -c 1 /dev/zero >> "$REC/live_now.mp4"
bash "$ROOT/app/upload-lives.sh"
check "a live on: the note goes again after 5 minutes (not 30)" \
      '[ "$(mtime_of "$ROOT/app/status-sent")" -ge $(( $(date +%s) - 60 )) ]'
ago "$REC/live_now.mp4" 10                               # the live has ended
bash "$ROOT/app/upload-lives.sh"; bash "$ROOT/app/upload-lives.sh"
check "once the recording stops, the uploads carry on" \
      '[ "$(count "$DRIVE" "Salsabeel live *.mp4")" = $((before + 2)) ] && [ ! -f "$ROOT/app/paused" ]'
head -c 4096 /dev/zero > "$REC/big.mp4"; ago "$REC/big.mp4" 10
printf '#!/bin/bash\nif [ "$1" = move ]; then sleep 60; fi\nexec %q "$@"\n' "$RCLONE" > "$ROOT/slow-rclone"   # a slow internet
chmod +x "$ROOT/slow-rclone"
printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=""\nLIVE_UPLOAD=off\n' "$REC" "$DRIVE" "$ROOT/slow-rclone" > "$ROOT/app/config.sh"
bash "$ROOT/app/upload-lives.sh" & up=$!
sleep 4; head -c 4096 /dev/zero > "$REC/live_again.mp4"   # a live starts mid-upload
for i in $(seq 1 40); do grep -q "upload is paused until it ends" "$ROOT/test.log" && break; head -c 1 /dev/zero >> "$REC/live_again.mp4"; sleep 1; done
check "LIVE_UPLOAD=off: an upload already running pauses when a live starts (it is not stopped or started again)" \
      'kill -0 "$up" 2>/dev/null && [ "$(count "$REC/Ready to upload" "*.mp4")" = 1 ] && grep -q "A live started: the upload is paused until it ends (what it has sent is kept)" "$ROOT/test.log"'
ago "$REC/live_again.mp4" 10; mv "$REC/live_again.mp4" "$ROOT/live_again.mp4"   # the live ends
for i in $(seq 1 180); do kill -0 "$up" 2>/dev/null || break; sleep 1; done
check "after the live the same upload carries on and finishes" \
      '! kill -0 "$up" 2>/dev/null && [ "$(count "$REC/Ready to upload" "*.mp4")" = 0 ] && grep -q "The recording has stopped: the upload carries on" "$ROOT/test.log" && [ "$(grep -c "^.*  Uploading " "$ROOT/test.log")" -ge 1 ]'
kill "$up" 2>/dev/null; rm -f "$ROOT/live_again.mp4"; setup "$DRIVE"

# Another room live (29 Dec, Brandon: "pause the upload when they are live and then when they aren't live the upload resumes"):
# the laptops share the internet. An upload waits while another room's laptop says it is live; an old note, no note or one
# that can't be read never holds anyone up; the same upload carries on after.
OR="$DRIVE/Reef lives/Uploader checks"; mkdir -p "$OR"; export SALSABEEL_UPLOADER_OTHER_EVERY=2
iso_ago() { local t=$(( $(date +%s) - $1 * 60 )); if [ "$(uname)" = "Darwin" ]; then date -u -r "$t" '+%Y-%m-%dT%H:%M:%SZ'; else date -u -d "@$t" '+%Y-%m-%dT%H:%M:%SZ'; fi; }
other_note() {   # live minutes-ago every
    printf '{ "room": "reef", "sentAt": "%s", "version": "x", "uploads": "on", "live": %s, "studio": "open", "noteEveryMinutes": %s, "freeGb": 300,\n  "recordings": [] }\n' \
        "$(iso_ago "$2")" "$1" "$3" > "$OR/Recordings.json"; rm -f "$ROOT/app/other-live"
}
ups() { count "$DRIVE" "Salsabeel live *.mp4"; }
before=$(ups); head -c 4096 /dev/zero > "$REC/while_reef.mp4"; ago "$REC/while_reef.mp4" 10; other_note true 2 10; : > "$ROOT/test.log"
bash "$ROOT/app/upload-lives.sh"
check "another room live (its note 2 minutes old): nothing uploads here, the log and the note say which room" \
      '[ "$(ups)" = "$before" ] && grep -q "The reef room is live: 1 upload(s) wait until it ends" "$ROOT/test.log" && now_is "$NOTE" "The reef room is live: 1 upload waits until it ends" && grep -q "^Waiting for: *the reef room.s live" "$NOTE"'
other_note false 0 10; bash "$ROOT/app/upload-lives.sh"
check "... its live ends: the upload carries on" '[ "$(ups)" = $((before + 1)) ] && grep -q "The reef room.s live has ended: uploads carry on" "$ROOT/test.log" && ! grep -q "^Waiting for:" "$NOTE"'
head -c 4096 /dev/zero > "$REC/stale_reef.mp4"; ago "$REC/stale_reef.mp4" 10; other_note true 16 10; bash "$ROOT/app/upload-lives.sh"
check "... a note older than its own noteEveryMinutes + 5 (laptop shut or offline) never holds an upload" '[ "$(ups)" = $((before + 2)) ]'
head -c 4096 /dev/zero > "$REC/no_note.mp4"; ago "$REC/no_note.mp4" 10; echo "not json" > "$OR/Recordings.json"; rm -f "$ROOT/app/other-live"; bash "$ROOT/app/upload-lives.sh"
check "... a note that can't be read never holds an upload" '[ "$(ups)" = $((before + 3)) ]'
head -c 4096 /dev/zero > "$REC/old_laptop.mp4"; ago "$REC/old_laptop.mp4" 10
printf '{ "room": "reef", "sentAt": "%s", "live": true,\n  "recordings": [] }\n' "$(iso_ago 50)" > "$OR/Recordings.json"; rm -f "$ROOT/app/other-live"
bash "$ROOT/app/upload-lives.sh"
check "... an older laptop's note (no noteEveryMinutes: hourly) 50 minutes old still counts" '[ "$(ups)" = $((before + 3)) ]'
SALSABEEL_UPLOADER_OTHER_ROOMS=off bash "$ROOT/app/upload-lives.sh"
check "... OTHER_ROOMS=off: it uploads anyway" '[ "$(ups)" = $((before + 4)) ]'
rm -f "$OR/Recordings.json" "$ROOT/app/other-live" "$ROOT/app/other-paused"
head -c 4096 /dev/zero > "$REC/mid_upload.mp4"; ago "$REC/mid_upload.mp4" 10; : > "$ROOT/test.log"
printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=""\nLIVE_UPLOAD=off\n' "$REC" "$DRIVE" "$ROOT/slow-rclone" > "$ROOT/app/config.sh"
bash "$ROOT/app/upload-lives.sh" & up=$!
sleep 4; other_note true 0 10
for i in $(seq 1 40); do grep -q "The reef room is live: the upload is held" "$ROOT/test.log" && break; sleep 1; done
check "another room goes live mid-upload: the upload is held (not stopped), within a few seconds" \
      'kill -0 "$up" 2>/dev/null && grep -q "The reef room is live: the upload is held until it ends" "$ROOT/test.log" && [ -s "$ROOT/app/other-paused" ]'
other_note false 0 10
for i in $(seq 1 40); do grep -q "The reef room.s live has ended: the upload carries on" "$ROOT/test.log" && break; sleep 1; done
wait "$up" 2>/dev/null
check "... its live ends: the same upload carries on and finishes (started once)" \
      'grep -q "The reef room.s live has ended: the upload carries on" "$ROOT/test.log" && [ "$(ups)" = $((before + 5)) ] && [ "$(grep -c "^.*Uploading Salsabeel live" "$ROOT/test.log")" = 1 ] && [ ! -e "$ROOT/app/other-paused" ]'
rm -f "$OR/Recordings.json" "$ROOT/app/other-live"; unset SALSABEEL_UPLOADER_OTHER_EVERY; setup "$DRIVE"

# Brandon's PC has copied a live ("Copied - ..."): it is deleted here; the others stay
head -c 4096 /dev/zero > "$DRIVE/Copied - Salsabeel live 2026-11-09 18-00.mp4"
head -c 4096 /dev/zero > "$DRIVE/Salsabeel live 2026-11-10 18-00.mp4"
rm -f "$ROOT/app/cleared-checked"
bash "$ROOT/app/upload-lives.sh"
check "a live Brandon's PC has copied is deleted from this Drive, and nothing else" \
      '[ ! -e "$DRIVE/Copied - Salsabeel live 2026-11-09 18-00.mp4" ] && [ -e "$DRIVE/Salsabeel live 2026-11-10 18-00.mp4" ]'
head -c 4096 /dev/zero > "$DRIVE/Copied - Salsabeel live 2026-11-09 19-00.mp4"; bash "$ROOT/app/upload-lives.sh"
check "... one taken a minute later waits for the next look" '[ -e "$DRIVE/Copied - Salsabeel live 2026-11-09 19-00.mp4" ]'
ago "$ROOT/app/cleared-checked" 3; bash "$ROOT/app/upload-lives.sh"
check "... and the next look is 2 minutes later, not a day (29 Dec: a second CLEAR_EVERY nearly made it a day)" '[ ! -e "$DRIVE/Copied - Salsabeel live 2026-11-09 19-00.mp4" ]'
bash "$ROOT/app/upload-lives.sh" --status-now
check "the status note says how many lives wait in Drive for the cloud" \
      'grep -q "not yet taken by the cloud: [1-9]" "$DRIVE/Uploader checks/Mac status.txt"'

# Google Drive full: the page says so (not "waiting for the internet")
printf '#!/bin/bash\nif [ "$1" = move ]; then for a in "$@"; do [ -n "${next:-}" ] && echo "ERROR : googleapi: Error 403: The user'"'"'s Drive storage quota has been exceeded., storageQuotaExceeded" >> "$a"; next=; [ "$a" = --log-file ] && next=1; done; exit 1; fi\nexec %q "$@"\n' "$RCLONE" > "$ROOT/full-rclone"
chmod +x "$ROOT/full-rclone"
printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=""\n' "$REC" "$DRIVE" "$ROOT/full-rclone" > "$ROOT/app/config.sh"
head -c 4096 /dev/zero > "$REC/when_full.mp4"; ago "$REC/when_full.mp4" 10
bash "$ROOT/app/upload-lives.sh"
check "Google Drive full: the live waits on the Mac, and the page says Drive is full" \
      '[ "$(count "$REC/Ready to upload" "*.mp4")" = 1 ] && grep -q "Google Drive is full" "$PAGE" && grep -q "Google Drive is full" "$ROOT/test.log"'
check "Google Drive full: the note says \"Google Drive is full: 1 live waits on the Mac\"" \
      'now_is "$NOTE" "Google Drive is full: 1 live waits on the Mac"'
# 1 Dec: each refused try re-sent 8.5 GB. Not again until Drive has more room, or a day has passed.
check "refused for want of room: it remembers, and says it waits for more room or a day" \
      '[ -f "$ROOT/app/refused" ] && grep -q "waits until Drive has more free space, or 24 hours" "$ROOT/test.log"'
n_ref=$(grep -c "it refused the upload" "$ROOT/test.log"); bash "$ROOT/app/upload-lives.sh"
check "... so the next run does not send it again" \
      '[ "$(grep -c "it refused the upload" "$ROOT/test.log")" = "$n_ref" ] && [ "$(count "$REC/Ready to upload" "*.mp4")" = 1 ]'
echo "$(( $(date +%s) - 25 * 3600 )) 0 full" > "$ROOT/app/refused"; bash "$ROOT/app/upload-lives.sh"
check "... but a day later it tries once more" 'grep -q "A day since Google Drive refused the upload: trying once more" "$ROOT/test.log"'
rm -f "$ROOT/app/refused"; setup "$DRIVE"; bash "$ROOT/app/upload-lives.sh"
check "... and a good upload clears it" '[ ! -f "$ROOT/app/refused" ] && [ "$(count "$REC/Ready to upload" "*.mp4")" = 0 ]'

# A short recording is a test, not a live: it goes beside the status note, never with the lives
before=$(count "$DRIVE" "Salsabeel live *.mp4")
head -c 4096 /dev/zero > "$REC/quick_test.mp4"; ago "$REC/quick_test.mp4" 10
setup "$DRIVE" 'MIN_LIVE_MB=1'
bash "$ROOT/app/upload-lives.sh"
check "a short test recording goes to Uploader checks/Short recordings, not with the lives" \
      '[ "$(count "$DRIVE/Uploader checks/Short recordings" "Short recording *.mp4")" = 1 ] && [ "$(count "$DRIVE" "Salsabeel live *.mp4")" = "$before" ]'
setup "$DRIVE"

# A new version mid-upload at full speed: installed, but the upload is never stopped for it
SITE="$ROOT/site"; mkdir -p "$SITE"; publish v9
head -c 4096 /dev/zero > "$REC/long_upload.mp4"; ago "$REC/long_upload.mp4" 10
printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=%q\nUPDATE_EVERY=20\n' "$REC" "$DRIVE" "$ROOT/slow-rclone" "file://$SITE" > "$ROOT/app/config.sh"
echo v8 > "$ROOT/app/VERSION"; touch "$ROOT/app/update-checked"
bash "$ROOT/app/upload-lives.sh" & up=$!
for i in $(seq 1 90); do kill -0 "$up" 2>/dev/null || break; sleep 1; done
check "a new version mid-upload is installed, and the upload carries on to the end (not started again)" \
      '! kill -0 "$up" 2>/dev/null && [ "$(cat "$ROOT/app/VERSION")" = v9 ] && grep -q "takes over after this upload (the upload carries on)" "$ROOT/test.log" && [ "$(count "$REC/Ready to upload" "*.mp4")" = 0 ]'
kill "$up" 2>/dev/null; cp upload-lives.sh "$ROOT/app/upload-lives.sh"; setup "$DRIVE"
bash "$ROOT/app/upload-lives.sh"

# Google Drive nearly full: only what fits goes up, oldest first; nothing is sent when nothing fits
cat > "$ROOT/small-rclone" <<EOF
#!/bin/bash
if [ "\$1" = about ]; then echo "{\"total\":15000,\"free\":\$(cat "$ROOT/drive-free")}"; exit 0; fi
exec "$RCLONE" "\$@"
EOF
chmod +x "$ROOT/small-rclone"
printf '[testdrive]\ntype = alias\nremote = %s\n' "$ROOT/Google Drive" > "$ROOT/rclone.conf"
printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=""\nDRIVE_MARGIN_MB=0\n' "$REC" "testdrive:Salsabeel lives" "$ROOT/small-rclone" > "$ROOT/app/config.sh"
echo 6000 > "$ROOT/drive-free"
head -c 4096 /dev/zero > "$REC/older.mp4"; agos "$REC/older.mp4" 900
head -c 4096 /dev/zero > "$REC/newer.mp4"; agos "$REC/newer.mp4" 600
before=$(count "$DRIVE" "Salsabeel live *.mp4")
RCLONE_CONFIG="$ROOT/rclone.conf" bash "$ROOT/app/upload-lives.sh"
check "Drive nearly full: only what fits is uploaded, and the other waits" \
      '[ "$(count "$DRIVE" "Salsabeel live *.mp4")" = $((before + 1)) ] && [ "$(count "$REC/Ready to upload" "*.mp4")" = 1 ]'
check "one uploaded, one waiting: the note says so (not \"Drive is full\")" \
      'now_is "$NOTE" "Uploaded one: 1 live waits, the next starts within a minute"'
echo 100 > "$ROOT/drive-free"
agos "$ROOT/app/status-sent" 360
RCLONE_CONFIG="$ROOT/rclone.conf" bash "$ROOT/app/upload-lives.sh"
check "nothing fits: nothing is sent, and the page says Drive is full" \
      '[ "$(count "$REC/Ready to upload" "*.mp4")" = 1 ] && grep -q "Google Drive is full" "$PAGE" && grep -q "wait on this Mac until there is room" "$ROOT/test.log"'
check "Drive full: the note goes again after 5 minutes, and says so" \
      '[ "$(mtime_of "$ROOT/app/status-sent")" -ge $(( $(date +%s) - 60 )) ] && now_is "$NOTE" "Google Drive is full: 1 live waits on the Mac"'
setup "$DRIVE"; bash "$ROOT/app/upload-lives.sh"

# Mid-upload: the note goes up from the progress loop, in the background, with the progress in it
cat > "$ROOT/progress-rclone" <<EOF
#!/bin/bash
if [ "\$1" = copyto ]; then sleep 3; fi    # a slow note must not hold up the progress loop
if [ "\$1" = move ]; then
    trap ':' USR2   # (like rclone: SIGUSR2 toggles its speed limit; it does not stop it)
    for a in "\$@"; do [ -n "\${next:-}" ] && log="\$a"; next=; [ "\$a" = --log-file ] && next=1; done
    echo "2026/11/11 12:00:00 NOTICE:    2.384 GiB / 5.678 GiB, 42%, 10.000 MiB/s, ETA 6m12s" >> "\$log"
    sleep 12
fi
exec "$RCLONE" "\$@"
EOF
chmod +x "$ROOT/progress-rclone"
printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=""\n' "$REC" "$DRIVE" "$ROOT/progress-rclone" > "$ROOT/app/config.sh"
head -c 4096 /dev/zero > "$REC/watched.mp4"; ago "$REC/watched.mp4" 10
agos "$ROOT/app/status-sent" 360
bash "$ROOT/app/upload-lives.sh" & up=$!
for i in $(seq 1 10); do sleep 1; now_is "$NOTE" "Uploading 42% (2.4 GB of 5.7 GB, about 6 minutes left)" && break; done
check "mid-upload: the note goes up while it uploads, with \"Uploading 42% (2.4 GB of 5.7 GB, about 6 minutes left)\"" \
      'kill -0 "$up" 2>/dev/null && now_is "$NOTE" "Uploading 42% (2.4 GB of 5.7 GB, about 6 minutes left)"'
check "mid-upload: the page kept updating while the note went up" 'grep -q "Uploading 42%" "$PAGE"'
wait "$up"
check "after the upload, the note says \"Nothing to upload\"" \
      'now_is "$NOTE" "Nothing to upload" && [ "$(count "$REC/Ready to upload" "*.mp4")" = 0 ]'
setup "$DRIVE"

# Uploading during a live: slowly, watching the line, and never the live recording itself
cat > "$ROOT/trickle-rclone" <<EOF
#!/bin/bash
if [ "\$1" = move ]; then exec "$RCLONE" "\$@" --disable Move; fi   # copy for real, so the speed cap shows
if [ "\$1" = rc ]; then   # like newer rclone (the Mac's): changing the speed needs a login
    case " \$* " in *" --user salsabeel --pass "*) ;; *)
        echo 'Failed to rc: operation "core/bwlimit" failed: authentication must be set up on the rc server to use "core/bwlimit"' >&2; exit 1 ;; esac
fi
exec "$RCLONE" "\$@"
EOF
chmod +x "$ROOT/trickle-rclone"
trickle_setup() { printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=""\n%s\n' "$REC" "$DRIVE" "$ROOT/trickle-rclone" "$1" > "$ROOT/app/config.sh"; }
start_live() {   # a pretend LIVE Studio, recording to $REC/on_air.mp4
    head -c 4096 /dev/zero > "$REC/on_air.mp4"; ago "$REC/on_air.mp4" 10
    printf '#!/bin/bash\nexec 3>>"%s"\nwhile :; do sleep 1 3>&-; done\n' "$REC/on_air.mp4" > "$ROOT/fakerec$$x/rec"
    bash "$ROOT/fakerec$$x/rec" & recpid=$!; sleep 1
}
stop_live() { kill "$recpid"; wait "$recpid" 2>/dev/null; }
# A live starting mid-upload is caught within seconds, even while the run is busy elsewhere (2 Dec: 11 minutes late)
head -c 4096 /dev/zero > "$REC/guarded.mp4"; ago "$REC/guarded.mp4" 10; : > "$ROOT/test.log"
printf 'WATCH_DIR=%q\nDEST=%q\nRCLONE=%q\nUPDATE_URL=""\nLIVE_UPLOAD=off\n' "$REC" "$DRIVE" "$ROOT/slow-rclone" > "$ROOT/app/config.sh"
SALSABEEL_UPLOADER_GUARD_EVERY=1 bash "$ROOT/app/upload-lives.sh" & up=$!
for i in $(seq 1 20); do grep -q "^.*  Uploading " "$ROOT/test.log" && break; sleep 1; done
start_live; t0=$(date +%s)
for i in $(seq 1 20); do grep -q "the upload is held at once" "$ROOT/test.log" && break; sleep 1; done
check "a live starting mid-upload holds the upload within seconds (no waiting for the run's next check)" \
      'grep -q "A live started: the upload is held at once" "$ROOT/test.log" && [ $(( $(date +%s) - t0 )) -le 6 ] && ps -axo stat=,args= | grep -F "$ROOT/slow-rclone move" | grep -v grep | grep -q "^ *T"'
stop_live; ago "$REC/on_air.mp4" 10; mv "$REC/on_air.mp4" "$ROOT/on_air_done.mp4"
for i in $(seq 1 180); do kill -0 "$up" 2>/dev/null || break; sleep 1; done
check "... and after the live the same upload carries on and finishes" \
      '! kill -0 "$up" 2>/dev/null && [ "$(count "$REC/Ready to upload" "*.mp4")" = 0 ] && [ ! -f "$ROOT/app/guard-held" ]'
kill "$up" 2>/dev/null; rm -f "$ROOT/on_air_done.mp4"; setup "$DRIVE"

LIVE7="$REC/Ready to upload/Salsabeel live 2026-11-07 18-02.mp4"
start_live; opened_before=$(opened); : > "$ROOT/test.log"
head -c 2500000 /dev/urandom > "$LIVE7"
rm -f "$ROOT/app/line-speeds" "$ROOT/app/line-learned"
trickle_setup 'LIVE_GUARD_EVERY=2'
agos "$ROOT/app/status-sent" 360
t0=$(date +%s)
bash "$ROOT/app/upload-lives.sh" & up=$!
seen_note=""; seen_page=""; seen_notice=""
for i in $(seq 1 40); do
    kill -0 "$up" 2>/dev/null || break
    grep -qE '^Now: +A live is on: uploading slowly \([0-9.]+ Mbit/s\), Salsabeel live 2026-11-07 18-02 [0-9]+%$' "$NOTE" 2>/dev/null && seen_note=1
    grep -q "Uploading slowly during the live" "$PAGE" 2>/dev/null && seen_page=1
    grep -q "Please leave the laptop open after the last live until uploads say Done" "$PAGE" 2>/dev/null && seen_notice=1
    sleep 1
done
wait "$up"; took=$(( $(date +%s) - t0 ))
check "a live on: it uploads anyway, from 1.5 Mbit/s (capped, $took seconds for 2.5 MB)" \
      '[ ! -e "$LIVE7" ] && [ -e "$DRIVE/Salsabeel live 2026-11-07 18-02.mp4" ] && [ "$took" -ge 6 ] && grep -q "uploading Salsabeel live 2026-11-07 18-02 at 1.5 Mbit/s, up to 4.0" "$ROOT/test.log"'
echo "===== DEBUG 3: test.log"; cat "$ROOT/test.log"
echo "===== DEBUG 3: note"; head -12 "$NOTE"
echo "===== DEBUG 3: app files"; ls "$ROOT/app"
echo "===== DEBUG 3: trickle-rclone"; cat "$ROOT/trickle-rclone" | head -30
