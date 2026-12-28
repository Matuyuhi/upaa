# Takes a picture of a window with the mascot: the picture's file, how many seconds from now the screen may still
# change, then screencapture's arguments. The mascot's gills sway and it blinks, so one capture keeps whichever
# pose shows at that moment. This captures all along, and once those seconds are over keeps the first picture that
# has come back twice, each time after just one other: the pose with the mouth closed, which the idle loop
# (core/src/render/Mascot.zig) shows between any two others, on a screen where nothing else changed meanwhile.
# Or the first one taken so many times in a row that no pose lasts as long (0.6 seconds at most): no mascot
# moves. When neither comes within a few seconds more, as with slow captures, the one taken most often in them.
. "$(dirname "$0")/keys.sh"
out="$1" settle="$2"
shift 2
takes="$(mktemp -d)"
longest=4 still=10
count=0 row=0 last= shown=(- - - -)
sleep "$settle" &
settling=$!
SECONDS=0
while [ "$SECONDS" -lt $((settle + longest)) ]; do
  count=$((count + 1))
  # One failed capture does not end the step (#451). With no picture at all, the last mv does.
  screencapture "$@" "$takes/$count.png" || { echo "$out: take $count failed after $SECONDS seconds"; continue; }
  sum="$(md5 -q "$takes/$count.png")"
  if [ "$sum" = "$last" ]; then row=$((row + 1)); else row=1 last="$sum" shown+=("$sum"); fi
  if kill -0 "$settling" 2>/dev/null; then rm "$takes/$count.png"; continue; fi
  changes=${#shown[@]}
  if [ "${shown[changes - 3]} ${shown[changes - 5]}" = "$sum $sum" ] || [ "$row" -ge "$still" ]; then
    echo "$out: take $count, after $((changes - 4)) changes, $row in a row"
    mv "$takes/$count.png" "$out"
    exit
  fi
done
read -r most kept <<< "$(md5 -r "$takes"/*.png | awk '{ seen[$1]++; file[$1] = $2 } END { for (sum in seen) if (seen[sum] > most) { most = seen[sum]; kept = file[sum] } print most, kept }')"
echo "$out: the picture taken $most times of the last $(ls "$takes" | wc -l)"
mv "$kept" "$out"
