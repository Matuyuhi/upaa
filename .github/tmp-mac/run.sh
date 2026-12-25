bash tests/screens/prepare.sh build/screenshots screens
bash tests/screens/open-file-at-line.sh build/screenshots; code=$?
p=build/screenshots/file-line; [ -f $p.png ] || p=$p-failed
sips -Z 1000 -s format jpeg -s formatOptions 60 $p.png --out /tmp/p.jpg > /dev/null
echo JPG-BEGIN; base64 -i /tmp/p.jpg | fold -w 1000; echo JPG-END
exit $code
