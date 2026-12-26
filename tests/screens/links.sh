# Addresses for the links shot of launch-screenshots.sh: in sentences and Markdown (a badge too: an image in a link), one
# too long for a line, a hyperlink (OSC 8) whose label is no address, and one printed twice. The pull requests are those
# that stand-in-gh.sh knows.
clear
echo 'Opened https://github.com/Matuyuhi/upaa/pull/70 for review.'
echo 'It closes [#16](https://github.com/Matuyuhi/upaa/issues/16).'
echo 'Badge: [![test](https://github.com/Matuyuhi/upaa/actions/workflows/test.yml/badge.svg)](https://github.com/Matuyuhi/upaa/actions/workflows/test.yml)'
echo 'Next: https://github.com/Matuyuhi/upaa/pull/71 https://github.com/Matuyuhi/notes/pull/72'
echo 'Notes: https://www.notion.so/matuyuhi/upaa-design-notes-0123456789abcdef0123456789abcdef'
echo 'See https://developer.apple.com/documentation/appkit/nssplitviewitem/inspector-with-view-controller-swift.type.method'
printf '\033]8;;https://github.com/Matuyuhi/upaa/pull/64\033\\%s\033]8;;\033\\\n' 'a hyperlinked label'
echo 'Again: https://github.com/Matuyuhi/upaa/pull/70'
