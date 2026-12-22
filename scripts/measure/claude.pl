# Draws as Claude Code does while it works: a spinner in the window's title, a block of lines drawn again in place under
# it, or both, each tick. claude.pl title|screen|both <seconds>
use strict;
use Time::HiRes qw(sleep time);
my ($what, $seconds) = @ARGV;
my $tick_s = 0.1;
my $block_lines = 6;
my $orange = 208;
my $tokens_per_tick = 37;
my @spinner = map { chr } (0x2802, 0x2804, 0x2810, 0x2820, 0x2840, 0x2880);
binmode STDOUT, ':utf8';
$| = 1;
my $end = time + $seconds;
for (my $i = 0; time < $end; $i++) {
  my $spin = $spinner[$i % @spinner];
  print "\e]0;$spin Fixing the build\a" if $what ne 'screen';
  if ($what ne 'title') {
    print "\e[${block_lines}A" if $i;
    printf "\e[38;5;%dm%s Working\x{2026} (%ds, %d tokens)\e[0m\e[K\n", $orange, $spin, $i * $tick_s, $i * $tokens_per_tick;
    print "\e[2m  line $_ of the block\e[0m\e[K\n" for 2 .. $block_lines;
  }
  sleep $tick_s;
}
