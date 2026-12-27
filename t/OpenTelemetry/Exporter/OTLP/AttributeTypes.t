#!/usr/bin/env perl

use Test2::V0;

use experimental 'signatures';

use JSON::MaybeXS;
use OpenTelemetry::Exporter::OTLP::Encoder::JSON;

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

done_testing;
