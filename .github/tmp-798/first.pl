# The first time the screens of the four tabs are written: when all four files are there, when they get their names, and when
# the script killed upaa (the marker file's time). With a process ID, it kills that one itself as soon as the files are there,
# one of them with the text the script looks for.
use strict; use warnings; use lib '.github/tmp-798'; use Look; use Time::HiRes qw(time stat);
my ($folder, $marker, $pid) = @ARGV;
my ($started, $killed) = (time);
my @files = Look::until_done($folder, sub {
  my ($here) = @_;
  if ($pid && !$killed && keys %$here == 4) {
    my $found = 0;
    for (keys %$here) { open my $file, '<', "$folder/$_" or next; local $/; my $text = <$file>; $found = 1 if defined $text && $text =~ /under-763/; }
    if ($found) { kill 9, $pid; $killed = time; }
  }
  return ($pid ? $killed && time > $killed + 0.3 : -e $marker && time > (stat $marker)[9] + 0.3) || time > $started + 100;
});
$killed ||= (stat $marker)[9] || time;
my @written = grep { $_->[2] || 1 } @files;
my @moved = grep { defined $_->[2] } @files;
# Written under a name of its own, then moved: the file that comes as that one goes.
my @temporary = grep { my $f = $_; defined $f->[2] || !grep { defined $_->[2] && abs($_->[2] - $f->[1]) < 0.002 } @files } @files;
printf "RESULT first write: %d files written, %d moved to their names\n", scalar @temporary, scalar @moved;
if (@temporary >= 4) {
  my $fourth = $temporary[3][1];
  printf "RESULT from the fourth file: names at %s ms, killed at %.1f ms\n",
    join(' ', map { defined $_->[2] ? sprintf('%.1f', 1000 * ($_->[2] - $fourth)) : 'never' } @temporary[0 .. 3]), 1000 * ($killed - $fourth);
}
