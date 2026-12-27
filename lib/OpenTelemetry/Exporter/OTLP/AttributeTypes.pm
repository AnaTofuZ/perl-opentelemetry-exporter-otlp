# ABSTRACT: Determines the types of attributes for the OTLP exporter

package OpenTelemetry::Exporter::OTLP::AttributeTypes;

our $VERSION = '0.023';

use strict;
use warnings;
use experimental 'signatures';

use OpenTelemetry::Exporter::OTLP::SemanticConventions;
use Types::Common::Numeric 'IntRange';
use Types::Standard qw( ArrayRef Bool Num );

# Perl compares integers below the lower limit as floating point numbers, so the
# ones closest to the limit look equal to it
my $MIN   = '-9223372036854775808';
my $INT64 = IntRange->of( $MIN, '9223372036854775807' )
    ->where( sub { $_ != $MIN || $_ eq $MIN } );

# The types that can be represented in OTLP, other than strings
my %OTLP = (
    bool   => Bool,
    double => Num,
    int    => $INT64,
);

my %CONVENTIONS;
while ( my ( $name, $type ) = each %OpenTelemetry::Exporter::OTLP::SemanticConventions::TYPES ) {
    next if $type =~ /\Astring/; # Already the default

    my $is_list = $type =~ s/\[\]\z//;
    $CONVENTIONS{$name} = {
        kind => $type,
        otlp => $is_list ? ArrayRef[ $OTLP{$type} ] : $OTLP{$type},
    };
}

# Returns the kind of value to encode this attribute as. This is a string if we
# do not know its type, or if the value does not match it
sub kind_of ( $class, $name, $value ) {
    my $entry = $CONVENTIONS{$name} // return 'string';
    return $entry->{otlp}->check($value) ? $entry->{kind} : 'string';
}

1;
