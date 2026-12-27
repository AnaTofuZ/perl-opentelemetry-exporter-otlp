# ABSTRACT: Determines the types of attributes for the OTLP exporter

package OpenTelemetry::Exporter::OTLP::AttributeTypes;

our $VERSION = '0.023';

use strict;
use warnings;
use experimental 'signatures';

use OpenTelemetry::Common ();
use OpenTelemetry::Exporter::OTLP::SemanticConventions;
use OpenTelemetry::X;
use Scalar::Util 'blessed';
use Types::Common::Numeric 'IntRange';
use Types::Standard qw( ArrayRef Bool Int LaxNum Num Str StrictNum );

my $logger = OpenTelemetry::Common::internal_logger;

# Perl compares integers below the lower limit as floating point numbers, so the
# ones closest to the limit look equal to it
my $MIN   = '-9223372036854775808';
my $INT64 = IntRange->of( $MIN, '9223372036854775807' )
    ->where( sub { $_ != $MIN || $_ eq $MIN } );

# The types that can be represented in OTLP
my %OTLP = (
    bool   => Bool,
    double => Num,
    int    => $INT64,
    string => Str,
);

# Used to find the kind of value for any other type. The order matters, because
# some of these are subtypes of later ones
my @KINDS = (
    [ bool   => Bool      ],
    [ int    => Int       ],
    [ double => LaxNum    ],
    [ double => StrictNum ],
    [ string => Str       ],
);

my ( %CONVENTIONS, %REGISTERED, %STRINGS, @STRING_PREFIXES );

my $CHECK = 1;

sub enable_checks  ( $class ) { $CHECK = 1; $class }
sub disable_checks ( $class ) { $CHECK = 0; $class }

sub _entry ( $kind, $is_list, $type = undef ) {
    my $otlp = $is_list ? ArrayRef[ $OTLP{$kind} ] : $OTLP{$kind};

    return { kind => $kind, otlp => $otlp, type => $type };
}

while ( my ( $name, $type ) = each %OpenTelemetry::Exporter::OTLP::SemanticConventions::TYPES ) {
    # Attributes are strings by default, so we only keep track of these to stop
    # users from changing their types
    if ( $type =~ /\Astring/ ) {
        $name =~ s/\*\z// ? push @STRING_PREFIXES, $name : $STRINGS{$name}++;
        next;
    }

    my $is_list = $type =~ s/\[\]\z//;
    $CONVENTIONS{$name} = _entry( $type, $is_list );
}

sub _is_convention ($name) {
    return 1 if $CONVENTIONS{$name} || $STRINGS{$name};
    return grep index( $name, $_ ) == 0, @STRING_PREFIXES;
}

sub _kind_for ($type) {
    for (@KINDS) {
        my ( $kind, $parent ) = @$_;
        return $kind if $type->is_a_type_of($parent);
    }
    return;
}

# Returns the type of the elements if this is a list or a subtype of one
sub _element_type ($type) {
    for ( my $t = $type; $t; $t = $t->parent ) {
        return $t->type_parameter
            if $t->is_parameterized && $t->parent->strictly_equals(ArrayRef);
    }
    return;
}

# Bool has a default coercion that turns any true value into a true boolean,
# including the string 'false'. Lists of Bool inherit it. Remove it unless the
# user has added coercions to the type
sub _without_default_coercion ( $type, $element ) {
    my $source = $element && $type->is_parameterized ? $element : $type;
    return $source->strictly_equals(Bool) ? $type->no_coercions : $type;
}

sub register ( $class, %types ) {
    my %new;

    for my $name ( sort keys %types ) {
        my $type = $types{$name};

        die OpenTelemetry::X->create(
            Invalid => "type for attribute '$name' is not a Type::Tiny type",
        ) unless blessed $type && $type->isa('Type::Tiny');

        my $element = _element_type($type);
        my $kind    = _kind_for( $element // $type ) // die OpenTelemetry::X->create(
            Unsupported => "type for attribute '$name' cannot be represented in OTLP: $type",
        );

        if ( _is_convention($name) ) {
            $logger->warn(
                'Ignoring type for an attribute defined in the semantic conventions',
                { attribute => $name, type => "$type" },
            );
            next;
        }

        $new{$name} = _entry(
            $kind, !!$element, _without_default_coercion( $type, $element ),
        );
    }

    # Register nothing unless all the types are valid
    @REGISTERED{ keys %new } = values %new;

    return $class;
}

# Lets users register types at compile time, before loading the SDK
sub import ( $class, @types ) { $class->register(@types) if @types }

# Returns the kind of value to encode this attribute as, and the value to encode.
# If we do not know its type, or if the value does not match it, this is a string
# with the original value.
# If checks are disabled, we assume that values match their types.
sub resolve ( $class, $name, $value ) {
    my $entry = $CONVENTIONS{$name} // $REGISTERED{$name}
        // return ( string => $value );

    my $new = $value;
    if ( my $type = $entry->{type} ) {
        # Coercions run the user's code. An error there should not stop us from
        # exporting the rest of the data
        my $ok = eval {
            $new = $type->coerce($value) if $type->has_coercion;
            !$CHECK || $type->check($new);
        };

        $logger->warn(
            'Error in the type registered for an attribute',
            { attribute => $name, error => $@ },
        ) unless defined $ok || !$@;

        return ( string => $value ) unless $ok;
    }

    return ( string => $value ) if $CHECK && !$entry->{otlp}->check($new);
    return ( $entry->{kind}, $new );
}

1;
