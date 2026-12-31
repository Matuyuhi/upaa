# What the folder of the tabs' screens has, looked at all the time from before they are first written: when all four files
# are there, and when all four have their tabs' names.
use strict; use warnings; use Time::HiRes qw(time usleep);
my ($label, $folder, $limit) = @ARGV;
my (@seen, $last, $full);
$last = '';
my $end = time + $limit;
while (time < $end) {
  my @names;
  if (opendir my $dir, $folder) { @names = sort grep { !/^\./ } readdir $dir; closedir $dir; }
  my $now = join ' ', @names;
  if ($now ne $last) { push @seen, [time, @names]; $last = $now; }
  $full = time if !$full && @names == 4;
  last if $full && time > $full + 2;
  usleep 200;
}
exit print "RESULT $label: never 4 files\n" unless $full;
my %final = map { $_ => 1 } @{$seen[-1]}[1 .. $#{$seen[-1]}];
my ($first, $there, $named, $at) = ($seen[0][0]);
for (@seen) {
  my ($time, @names) = @$_;
  my $right = grep { $final{$_} } @names;
  if (!$there && @names == 4) { $there = $time; $at = $right; }
  $named = $time if !$named && $right == 4 && @names == 4;
}
printf "RESULT %s: 4 files %.1f ms after the first, %d of them named then; all named %.1f ms later\n",
  $label, 1000 * ($there - $first), $at, 1000 * ($named - $there);
