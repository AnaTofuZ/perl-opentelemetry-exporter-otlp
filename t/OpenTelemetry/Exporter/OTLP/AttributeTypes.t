#!/usr/bin/env perl

use Test2::V0;
use Test2::Tools::OpenTelemetry;

use experimental 'signatures';

use JSON::MaybeXS;
use OpenTelemetry::Exporter::OTLP::AttributeTypes;
use OpenTelemetry::Exporter::OTLP::Encoder::JSON;
use Type::Tiny;
use Types::Common::Numeric 'PositiveInt';
use Types::Standard qw( ArrayRef Bool Dict Enum Int Num Str StrictNum );

my $encoder = OpenTelemetry::Exporter::OTLP::Encoder::JSON->new;

# Checks the serialised payload, since that is where the types are visible
sub encoded ( $name, $value ) {
    my $json = $encoder->serialise(
        $encoder->encode_attributes({ $name => $value })
    );
    $json =~ s/\A\[\{(?:"key":"[^"]+",)?"value":(.*?)(?:,"key":"[^"]+")?\}\]\z/$1/r;
}

subtest 'Types in the semantic conventions' => sub {
    is encoded( 'http.response.status_code' => 200   ), '{"intValue":"200"}', 'Integer from number';
    is encoded( 'http.response.status_code' => '200' ), '{"intValue":"200"}', 'Integer from string';

    my $interpolated = 200;
    my $string = "$interpolated";
    is encoded( 'http.response.status_code' => $interpolated ), '{"intValue":"200"}',
        'Integer that has been used as a string';

    is encoded( 'server.port'             => '8080' ), '{"intValue":"8080"}', 'server.port';
    is encoded( 'http.response.body.size' => '12'   ), '{"intValue":"12"}',   'http.response.body.size';

    is encoded( 'gen_ai.request.temperature' => '0.5' ), '{"doubleValue":0.5}', 'Double from string';
    is encoded( 'gen_ai.request.temperature' => 1     ), '{"doubleValue":1}',   'Double from integer';

    is encoded( 'gen_ai.request.temperature' => 9**9**9 ),
        '{"doubleValue":"Infinity"}', 'Infinity is a string in JSON';
    is encoded( 'gen_ai.request.temperature' => -9**9**9 ),
        '{"doubleValue":"-Infinity"}', 'Negative infinity is a string in JSON';

    is encoded( 'error.handled'    => 1 ), '{"stringValue":"1"}', 'Not in the conventions';
    is encoded( 'exception.escaped' => 1   ), '{"boolValue":true}',  'True';
    is encoded( 'exception.escaped' => !!0 ), '{"boolValue":false}', 'False';

    is encoded( 'http.request.method' => 1 ), '{"stringValue":"1"}',
        'Conventions say this is a string';
};

subtest 'Values that do not match their type' => sub {
    is encoded( 'server.port' => $_ ), qq({"stringValue":"$_"}), "'$_' is not an integer"
        for '', 'abc', '80a', '1.5', '0x50', '+80', ' 80';

    is encoded( 'server.port' => "80\n" ), '{"stringValue":"80\n"}',
        'Trailing newline is not ignored';

    is encoded( 'server.port' => [ 80 ] ),
        '{"arrayValue":{"values":[{"stringValue":"80"}]}}',
        'Unexpected list';

    is encoded( 'exception.escaped' => $_ ), qq({"stringValue":"$_"}), "'$_' is not a boolean"
        for 'true', 'false', '2';

    is encoded( 'server.port' => '080' ), '{"intValue":"80"}', 'Leading zeroes are dropped';

    is encoded( 'server.port' => undef ), '{}', 'Undefined';
};

subtest 'Integer limits' => sub {
    is encoded( 'server.port' => $_ ), qq({"intValue":"$_"}), "$_ fits"
        for '0', '-1', '9223372036854775807', '-9223372036854775808';

    is encoded( 'server.port' => $_ ), qq({"stringValue":"$_"}), "$_ does not fit"
        for '9223372036854775808', '10000000000000000000',
            '-9223372036854775809', '-9223372036854776000', '-10000000000000000000';
};

subtest 'Lists' => sub {
    # Finds the only list in the conventions that is not a list of strings
    my ($name) = grep $OpenTelemetry::Exporter::OTLP::SemanticConventions::TYPES{$_} eq 'int[]',
        keys %OpenTelemetry::Exporter::OTLP::SemanticConventions::TYPES;

    is encoded( $name => [ 1, '2' ] ),
        '{"arrayValue":{"values":[{"intValue":"1"},{"intValue":"2"}]}}', 'List';

    is encoded( $name => [ 1, 'b' ] ),
        '{"arrayValue":{"values":[{"stringValue":"1"},{"stringValue":"b"}]}}',
        'Lists do not mix types';

    is encoded( $name => 1 ), '{"stringValue":"1"}', 'Not a list';
};

subtest 'Only attributes have types' => sub {
    is $encoder->encode_anyvalue({ 'server.port' => 80 }), {
        kvlistValue => {
            values => [
                { key => 'server.port', value => { stringValue => 80 } },
            ],
        },
    }, 'Keys in nested data are not attribute names';
};

my $types = 'OpenTelemetry::Exporter::OTLP::AttributeTypes';

subtest 'Registered types' => sub {
    is encoded( 'my.int' => 1 ), '{"stringValue":"1"}', 'Not registered yet';

    $types->register(
        'my.int'      => Int,
        'my.num'      => Num,
        'my.strict'   => StrictNum,
        'my.bool'     => Bool,
        'my.str'      => Str,
        'my.enum'     => Enum[qw( a b )],
        'my.positive' => PositiveInt,
        'my.list'     => ArrayRef[Int],
        'my.bools'    => ArrayRef[Bool],
    );

    is encoded( 'my.int'      => '1'     ), '{"intValue":"1"}',      'Int';
    is encoded( 'my.num'      => '1.5'   ), '{"doubleValue":1.5}',   'Num';
    is encoded( 'my.strict'   => '1.5'   ), '{"doubleValue":1.5}',   'StrictNum';
    is encoded( 'my.bool'     => 0       ), '{"boolValue":false}',   'Bool';
    is encoded( 'my.bool'     => 'false' ), '{"stringValue":"false"}', 'Bool is not coerced by default';
    is encoded( 'my.bools'    => ['false'] ),
        '{"arrayValue":{"values":[{"stringValue":"false"}]}}', 'Nor are lists of Bool';
    is encoded( 'my.bools'    => [ 1, 0 ] ),
        '{"arrayValue":{"values":[{"boolValue":true},{"boolValue":false}]}}', 'List of Bool';
    is encoded( 'my.list'     => [ 1, undef ] ),
        '{"arrayValue":{"values":[{"stringValue":"1"},{}]}}', 'List with undefined elements';
    is encoded( 'my.str'      => 1       ), '{"stringValue":"1"}',   'Str';
    is encoded( 'my.enum'     => 'a'     ), '{"stringValue":"a"}',   'Subtype of a string';
    is encoded( 'my.positive' => 1       ), '{"intValue":"1"}',      'Subtype of an integer';
    is encoded( 'my.positive' => -1      ), '{"stringValue":"-1"}',  'Subtype is checked';
    is encoded( 'my.int' => '9223372036854775808' ),
        '{"stringValue":"9223372036854775808"}', 'Valid type, but not valid in OTLP';
    is encoded( 'my.list'     => [ '1' ] ),
        '{"arrayValue":{"values":[{"intValue":"1"}]}}', 'List';
};

subtest 'Lists with a minimum length' => sub {
    my $type = eval { ArrayRef[ Bool, 1 ] }
        or skip_all 'Not supported by this version of Type::Tiny';

    $types->register( 'my.some' => $type );
    is encoded( 'my.some' => ['false'] ),
        '{"arrayValue":{"values":[{"stringValue":"false"}]}}', 'Bool is not coerced by default';
};

subtest 'Import' => sub {
    $types->import( 'my.imported' => Int );
    is encoded( 'my.imported' => 1 ), '{"intValue":"1"}', 'Registers types';
};

subtest 'Custom types' => sub {
    my $yes_no  = Bool->no_coercions->plus_coercions( Enum[qw( yes no )], sub { $_ eq 'yes' } );
    my $rounded = Type::Tiny->new( name => 'Rounded', parent => Int )
        ->plus_coercions( Num, sub { sprintf '%.0f', $_ } );

    $types->register(
        'my.yes_no'  => $yes_no,
        'my.rounded' => $rounded,
        'my.rounds'  => ArrayRef[$rounded],
        'my.split'   => ArrayRef->of(Bool)->no_coercions
            ->plus_coercions( Str, sub { [ split /,/ ] } ),
        'my.broken'  => Int->plus_coercions( Str, sub { die 'oops' } ),
    );

    is encoded( 'my.yes_no' => 'yes'   ), '{"boolValue":true}',      'Coerced to true';
    is encoded( 'my.yes_no' => 'no'    ), '{"boolValue":false}',     'Coerced to false';
    is encoded( 'my.yes_no' => 'maybe' ), '{"stringValue":"maybe"}', 'Cannot be coerced';

    is encoded( 'my.split' => '1,0' ),
        '{"arrayValue":{"values":[{"boolValue":true},{"boolValue":false}]}}', 'Coerced to a list';

    is encoded( 'my.rounded' => 1.7 ), '{"intValue":"2"}', 'Named type';

    my $list = [ 1.7, 3 ];
    is encoded( 'my.rounds' => $list ),
        '{"arrayValue":{"values":[{"intValue":"2"},{"intValue":"3"}]}}', 'List';
    is $list, [ 1.7, 3 ], 'Original value is not modified';

    is messages {
        is encoded( 'my.broken' => 'x' ), '{"stringValue":"x"}', 'Errors do not stop the export';
    }, [
        [ warning => OpenTelemetry => match qr/^Error in the type .*oops/s ],
    ], 'Errors are logged';
};

subtest 'Registration errors' => sub {
    like dies { $types->register( 'my.bad' => 'Int' ) },
        qr/not a Type::Tiny type/, 'Not a type';

    like dies { $types->register( 'my.bad' => $_ ) },
        qr/cannot be represented in OTLP/, "$_ is not supported"
        for Dict[ a => Int ], ArrayRef, ArrayRef[ ArrayRef[Int] ], Int | ArrayRef;

    ok dies { $types->register( 'my.a' => Int, 'my.b' => 'Int' ) }, 'One valid, one not';
    is encoded( 'my.a' => 1 ), '{"stringValue":"1"}', 'Nothing was registered';

    for (
        [ 'server.port',              Str, 80, '{"intValue":"80"}'   ],
        [ 'http.request.method',      Int, 1,  '{"stringValue":"1"}' ],
        [ 'http.request.header.x-id', Int, 1,  '{"stringValue":"1"}' ],
    ) {
        my ( $name, $type, $value, $want ) = @$_;

        is messages { $types->register( $name => $type ) }, [
            [ warning => OpenTelemetry => match qr/^Ignoring type .*\Q$name\E/ ],
        ], "Conflict is logged for $name";

        is encoded( $name => $value ), $want,
            "Semantic conventions take precedence for $name";
    }

    # Looks like a name in the conventions, but is not one of them
    $types->register( 'http.request.headers' => Int );
    is encoded( 'http.request.headers' => 1 ), '{"intValue":"1"}', 'Not in the conventions';
};

subtest 'Disabling checks' => sub {
    $types->register( 'my.checked' => PositiveInt );
    is encoded( 'my.checked' => -1 ), '{"stringValue":"-1"}', 'Checked by default';

    $types->disable_checks;

    is warnings {
        is encoded( 'my.checked'  => -1    ), '{"intValue":"-1"}',     'Registered type is not checked';
        is encoded( 'server.port' => 80    ), '{"intValue":"80"}',     'Valid values are not affected';
        is encoded( 'server.port' => 'abc' ), '{"intValue":"0"}',      'Invalid integer';
        is encoded( 'my.num'      => 'abc' ), '{"doubleValue":0}',     'Invalid double';
        is encoded( 'my.bool'     => 'abc' ), '{"boolValue":true}',    'Invalid boolean';
        is encoded( 'my.yes_no'   => 'yes' ), '{"boolValue":true}',    'Values are still coerced';
        is encoded( 'my.other'    => 1     ), '{"stringValue":"1"}',   'Unknown types are still strings';
        is encoded( 'server.port' => 9**9**9 ), '{"intValue":"0"}',  'Infinity as an integer';
        is encoded( 'server.port' => 'nan' ), '{"intValue":"0"}',      'NaN as an integer';
        is encoded( 'server.port' => undef ), '{}',                    'Undefined';
    }, [
        match qr{^Argument "abc" isn't numeric},
        match qr{^Argument "abc" isn't numeric},
    ], 'Perl warns about values that are not numbers';

    $types->enable_checks;
    is encoded( 'my.checked' => -1 ), '{"stringValue":"-1"}', 'Checks can be enabled again';
};

done_testing;
