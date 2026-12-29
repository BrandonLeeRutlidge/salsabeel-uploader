#!/bin/bash
# The page the laptop gets, old way (main) and new way (this branch), on this Mac: byte for byte, and how long each takes.
cd "$(dirname "$0")" || exit 1
W=$(mktemp -d); mkdir -p "$W/ready"; touch "$W/ready/x"
sed -n '/^write_status() {/,/^}/p' old-upload-lives.sh > "$W/ws-old.sh"
sed -n '/^write_status() {/,/^}/p' upload-lives.sh > "$W/ws-new.sh"
echo "awk on PATH: $(command -v awk)"; /usr/bin/awk -version 2>&1 | head -1; echo "bash: $BASH_VERSION"
now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
for v in old new; do
  for i in 1 2 3 4; do
    ( line_report() { echo "87.3 Mbit/s up (measured 20:40, last 5 uploads)"; }
      TEMPLATE="$PWD/status-page.html"; READY="$W/ready"; FILES_LABEL="Salsabeel live 2026-12-18 20-00.mp4, Salsabeel live 2026-12-18 23-00 (2).mp4"
      . "$W/ws-$v.sh"; PAGE="$W/page-$v-$i"
      t0=$(now)
      case $i in
        1) write_status preparing "Live finished" "Getting today&#39;s live ready to upload" "Please leave the Mac on, with the lid open, until this says Done. You can carry on using it." 0 "Starting the upload" "Starting upload · Salsabeel" ;;
        2) write_status uploading "Uploading" "Uploading today&#39;s live" "Please leave the Mac on, with the lid open, until this says Done. You can carry on using it." 42 "2.4 GB of 5.7 GB · about 6 minutes left" "42% · Salsabeel" ;;
        3) write_status retry "Paused for the live" "Upload paused while you are live" "A live is on, so the upload waits and carries on by itself once the recording stops. Leave the Mac on." 17 "Carries on after the live" "Paused · Salsabeel" ;;
        4) write_status done "Done" "The live is in Google Drive" "All done. You can turn the Mac off now." 100 "Uploaded at 21:14" "Done · Salsabeel" ;;
      esac
      t1=$(now); echo "$v page $i: $(perl -e "printf '%.3f', $t1 - $t0") s" )
  done
done
for i in 1 2 3 4; do
  if cmp -s "$W/page-old-$i" "$W/page-new-$i"; then echo "page $i: byte for byte the same ($(wc -c < "$W/page-new-$i") bytes, sha256 $(shasum -a 256 "$W/page-new-$i" | cut -c1-16))"
  else echo "page $i: DIFFERENT"; diff "$W/page-old-$i" "$W/page-new-$i" | head -10; fi
done
echo "PATH line, as shipped:"; grep -n 'PATH="/opt/homebrew/bin' upload-lives.sh old-upload-lives.sh
( unset SALSABEEL_UPLOADER_TEST; PATH=/usr/bin:/bin; eval "$(grep 'PATH="/opt/homebrew/bin' upload-lives.sh)"; echo "new, without the test variable: $PATH" )
( PATH=/usr/bin:/bin; eval "$(grep 'PATH="/opt/homebrew/bin' old-upload-lives.sh)"; echo "old:                              $PATH" )
( SALSABEEL_UPLOADER_TEST=1; PATH=/usr/bin:/bin; eval "$(grep 'PATH="/opt/homebrew/bin' upload-lives.sh)"; echo "new, under the self-test:       $PATH" )
