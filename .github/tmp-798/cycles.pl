# How long after the last of a round of files is written the names are in place, over many rounds.
use strict; use warnings; use lib '.github/tmp-798'; use Look; use Time::HiRes qw(time);
my ($folder, $limit) = @ARGV;
my $end = time + $limit;
my @files = grep { defined $_->[2] } Look::until_done($folder, sub { time > $end });
my (@rounds);
for (sort { $a->[1] <=> $b->[1] } @files) {
  push @rounds, [] if !@rounds || $_->[1] - $rounds[-1][-1][1] > 1;
  push @{$rounds[-1]}, $_;
}
my @whole = grep { @$_ == 4 } @rounds;
printf "RESULT rounds: %d, with all four files: %d\n", scalar @rounds, scalar @whole;
my @late;
for (@whole) {
  my $fourth = $_->[3][1];
  my @names = sort { $a <=> $b } map { 1000 * ($_->[2] - $fourth) } @$_;
  push @late, [@names];
}
print 'RESULT last name in place, ms after the fourth file: ', join(' ', map { sprintf '%.1f', $_ } sort { $a <=> $b } map { $_->[3] } @late), "\n";
print 'RESULT first name in place, ms after the fourth file: ', join(' ', map { sprintf '%.1f', $_ } sort { $a <=> $b } map { $_->[0] } @late), "\n";
