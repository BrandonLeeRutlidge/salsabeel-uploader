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


echo "===== DEBUG 2: where one uploader run spends its time on a Mac"
head -c 4096 /dev/zero > "$REC/one.mp4"; ago "$REC/one.mp4" 10
setup "$DRIVE"
for pass in 1; do
  t0=$(date +%s); PS4='+ $SECONDS ' bash -x ./upload-lives.sh 2> "$ROOT/trace"; t1=$(date +%s)
  echo "pass $pass: $((t1 - t0)) s"
  grep -aE '^\++ [0-9]+ ' "$ROOT/trace" | grep -avE '^\++ [0-9]+ page=' | awk '{ s=$2; if (s != last) { print "LAST " prev; print "FIRST " substr($0,1,150) } else if ($0 ~ / (sleep|wait|kill|rclone|caffeinate|osascript|open) /) print "     " substr($0,1,150); last=s; prev=substr($0,1,150) }' | head -200
done
