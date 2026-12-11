# The classic: is Perl, compiled ahead of time through Ruby, faster than perl?
sub fib {
    my $n = shift;
    return $n < 2 ? $n : fib($n - 1) + fib($n - 2);
}
print fib(32), "\n";
