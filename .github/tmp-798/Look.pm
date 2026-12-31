# What a folder has, looked at all the time: when each file came and when it went, as a list of [name, came, went].
package Look;
use strict; use warnings; use Time::HiRes qw(time usleep);
sub until_done {
  my ($folder, $done) = @_;
  my (%here, @files);
  while (1) {
    my %now;
    if (opendir my $dir, $folder) { $now{$_} = 1 for grep { !/^\./ } readdir $dir; closedir $dir; }
    my $time = time;
    for (keys %now) { next if $here{$_}; push @files, $here{$_} = [$_, $time, undef]; }
    for (keys %here) { next if $now{$_}; $here{$_}[2] = $time; delete $here{$_}; }
    last if $done->(\%here);
    usleep 150;
  }
  return @files;
}
1;
