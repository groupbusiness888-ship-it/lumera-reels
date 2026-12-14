#!/bin/bash
# Publish one video as an Instagram TRIAL reel (shown only to non-followers, not on the profile).
# Usage: publish_trial.sh /path/to/video.mp4 /path/to/caption.txt
set -euo pipefail
VIDEO="$1"; CAPTION_FILE="$2"
REPO="$HOME/lumera-reels-host"
IG_USER="30284703141122285"
ACCOUNT="instagram_bertat-plumer"
NAME="$(date +%Y%m%d-%H%M%S)-$(basename "$VIDEO")"

cd "$REPO"
mkdir -p videos
cp "$VIDEO" "videos/$NAME"
git add "videos/$NAME"
git commit -qm "Add $NAME" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
git push -q
URL="https://raw.githubusercontent.com/groupbusiness888-ship-it/lumera-reels/main/videos/$NAME"

# wait until GitHub serves the file
for i in $(seq 1 20); do
  code=$(curl -s -o /dev/null -w '%{http_code}' -I "$URL")
  [ "$code" = "200" ] && break; sleep 3
done

python3 -c "
import json,sys
print(json.dumps({'media_type':'REELS','video_url':sys.argv[1],'caption':open(sys.argv[2]).read().strip(),
 'trial_params':{'graduation_strategy':'MANUAL'}}, ensure_ascii=False))" "$URL" "$CAPTION_FILE" > /tmp/lumera_body.json
cp /tmp/lumera_body.json body.json
CREATE=$(composio proxy "https://graph.instagram.com/v22.0/$IG_USER/media" -t instagram --account "$ACCOUNT" -X POST -H 'content-type: application/json' -d @body.json 2>&1 | grep -v '^Tip')
rm -f body.json
CID=$(echo "$CREATE" | python3 -c "import json,sys; print(json.load(sys.stdin)['id'])") || { echo "CREATE FAILED: $CREATE"; exit 1; }
echo "container $CID"

for i in $(seq 1 40); do
  ST=$(composio proxy "https://graph.instagram.com/v22.0/$CID?fields=status_code" -t instagram --account "$ACCOUNT" 2>&1 | grep -v '^Tip' | python3 -c "import json,sys; print(json.load(sys.stdin).get('status_code',''))")
  [ "$ST" = "FINISHED" ] && break
  [ "$ST" = "ERROR" ] && { echo "PROCESSING ERROR"; exit 1; }
  sleep 6
done

PUB=$(composio proxy "https://graph.instagram.com/v22.0/$IG_USER/media_publish" -t instagram --account "$ACCOUNT" -X POST -H 'content-type: application/json' -d "{\"creation_id\":\"$CID\"}" 2>&1 | grep -v '^Tip')
MID=$(echo "$PUB" | python3 -c "import json,sys; print(json.load(sys.stdin)['id'])") || { echo "PUBLISH FAILED: $PUB"; exit 1; }
LINK=$(composio proxy "https://graph.instagram.com/v22.0/$MID?fields=permalink" -t instagram --account "$ACCOUNT" 2>&1 | grep -v '^Tip' | python3 -c "import json,sys; print(json.load(sys.stdin).get('permalink',''))")
echo "PUBLISHED $MID $LINK"
echo "$(date '+%Y-%m-%d %H:%M') | $(basename "$VIDEO") | $MID | $LINK" >> "$REPO/published.log"
